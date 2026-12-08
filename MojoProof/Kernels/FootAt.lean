import MojoProof.Kernels.FootInv

/-!
# The places of a footprint's accesses, from its summaries

Every effect of a path that `Kernel.footOf` accepts is at its footprint's place
(`Kernel.Foot.EffAt`), at each thread's start, for every footprint: the first of the three steps
of `Kernel.Foot.Step` from `Kernel.Foot.Pre` and the summaries (docs/proofs/safe.md, "The theorem
over a launch family (plan)"). No module of the witness check imports it.

* `Sym.Kernel.FootBuf.width`: a buffer's element width, the constant of its extent.
* `Sym.Kernel.Foot.EffAt.wd_congr`: `Kernel.Foot.EffAt` at widths that agree on the buffers.
* `Sym.Valuation.mem_blocksWith`: a block of a path is the last block of a prefix of it.
* `Sym.Kernel.pathAccs_effAcc`: `Kernel.pathAccs` reads each effect of each block of its path.
* `Sym.Kernel.effAcc_none`, `Sym.Kernel.effAcc_acc`: the cases of an effect it reads, a load of a
  `byval` copy or an access of a buffer.
* `Sym.SNode.eval_gep_ok`, `Sym.SNode.eval_extract_ok`: a `getelementptr` or `extractvalue`
  node with a value has operands with values.
* `Sym.Kernel.resolve_single`, `Sym.Kernel.paramOf_some`: a pointer that resolves in one summary
  to a register, and the parameter a register names.
* `LLVM.Param.byval_of_pointer`, `LLVM.Param.pointer_of_buffer`, `Sym.Kernel.argBlock_ptr`,
  `Sym.Kernel.argBlock_buf`: a pointer parameter has no `byval`, a buffer one (a `byval` copy of
  a struct of a pointer) is no pointer one, and the argument of either that names a block is the
  pointer to it at offset 0 or a struct whose first element it is.
* `Sym.Kernel.FootBuf.Covers`, `Sym.Kernel.addBuf_covers` and `Sym.Kernel.addBuf_fold`: each
  access `footOf` collects has a buffer of the footprint with its parameter, extent, alignment
  and space that writes where it writes and is `!invariant.load` where it is.
* `Sym.Kernel.Foot.Pre.arg_regs`: the start installs each argument of a parameter without `byval`
  in its register; `Sym.Kernel.start_entry`: a thread's entry valuation runs the kernel at its
  number and frame.
* `Sym.Kernel.footOf_phi_ret`: no block of a path that `footOf` accepts exits with a `phi` when
  its last one returns; `Sym.Kernel.indexKey_gidx`: an index with a key is a global index of a
  prefix's context, or the `sext` of its `trunc`.
* `Sym.Kernel.Foot.Pre.base_at`: the base of a buffer's access is the pointer to the buffer's
  block at offset 0, on a memory that keeps the thread's copies.
* `Sym.Kernel.Foot.effAt_reach`: every effect of a block of a path of `footOf`'s, reached from a
  thread's entry valuation by the exits before it, on a memory that keeps the start's blocks, is
  at its place; `Sym.Kernel.Foot.effAt_path`: so at every block of a walked path.
* `Sym.Kernel.Foot.Accs.of_foot`: so the run of the path's last block keeps `Kernel.Foot.Accs` at
  the next thread (`Kernel.Foot.Accs.path`).
-/

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- **A buffer's element width**: the constant `w` of its extent `.mul (.word q) (.const w)`, the
form `Kernel.accOf` gives every buffer (the stored size of its accesses' type); 0 for another
extent. -/
def _root_.MojoProof.Sem.Kernel.FootBuf.width (e : Kernel.FootBuf) : Nat :=
  match e.extent with
  | .mul _ (.const w) => w
  | _ => 0

/-- **`Kernel.Foot.EffAt` at two widths that agree on the buffers**: for every footprint `F`,
kernel, arguments, indices, widths `wd` and `wd'` equal at each buffer of `F`, valuation, node
values and effect, the effect is at `F`'s place at `wd` exactly when it is at `wd'`: `EffAt`
reads the width at `F`'s buffers only. -/
theorem Kernel.Foot.EffAt.wd_congr {F : Kernel.Foot} {fn : Func} {args : List Val}
    {ix : Kernel.FootBuf → Nat → Nat → Prop} {wd wd' : Kernel.FootBuf → Nat}
    (hwd : ∀ e ∈ F.bufs, wd e = wd' e) {V : Valuation} {vs : List (Except Fault Val)}
    {x : SEff} (h : Kernel.Foot.EffAt F fn args ix wd V vs x) :
    Kernel.Foot.EffAt F fn args ix wd' V vs x := by
  cases x with
  | load lbl pc p =>
    intro dst vol t a pv al md hs y q hy hq
    rcases h dst vol t a pv al md hs y q hy hq with h | ⟨e, he, h1, h2, h3, h4, h5⟩
    · exact .inl h
    · exact .inr ⟨e, he, h1, h2, h3, by rw [← hwd e he]; exact h4, by rw [← hwd e he]; exact h5⟩
  | store lbl pc v p =>
    intro dst vol t pv a pv' al md hs y q hy hq
    obtain ⟨e, he, h1, h2, h4, h5⟩ := h dst vol t pv a pv' al md hs y q hy hq
    exact ⟨e, he, h1, h2, by rw [← hwd e he]; exact h4, by rw [← hwd e he]; exact h5⟩
  | alloca => exact h
  | live => exact h

/-- **A block of a path is the last block of a prefix**: for every flag, valuation `V`, label,
summary and path `(l, ds, S) :: ps`, each member of `V.blocksWith contract l S ps` is
`V.lastWith contract l S qs` for a prefix `qs` of `ps`. -/
theorem Valuation.mem_blocksWith {contract : Bool} :
    ∀ {V : Valuation} {l : Nat} {S : Summary} {ps : List (Nat × List Cond × Summary)}
      {b : Valuation × Nat × Summary}, b ∈ V.blocksWith contract l S ps →
      ∃ qs, qs <+: ps ∧ b = V.lastWith contract l S qs
  | V, l, S, [], b, hb => by
    rw [Valuation.blocksWith, List.mem_singleton] at hb
    exact ⟨[], List.prefix_refl _, hb⟩
  | V, l, S, (l', ds', S') :: ps, b, hb => by
    rw [Valuation.blocksWith, List.mem_cons] at hb
    rcases hb with rfl | hb
    · exact ⟨[], List.nil_prefix, rfl⟩
    · obtain ⟨qs, hq, rfl⟩ := Valuation.mem_blocksWith hb
      exact ⟨(l', ds', S') :: qs, List.cons_prefix_cons.2 ⟨rfl, hq⟩, rfl⟩

/-- **`Kernel.pathAccs` reads each effect of its path**: for every program, kernel, fuel,
summaries `pre`, guards `gs`, path `ps` that `Kernel.pathAccs` accepts and split
`ps₀ ++ (l, ds, S) :: rest` of it, each effect of `S` has an access or none (`Kernel.effAt`) at
the split's context and the guards taken before it (`Kernel.guardsTo`). -/
theorem Kernel.pathAccs_effAcc {P : Program} {fn : Func} {fuel : Nat} {l : Nat} {ds : List Cond}
    {S : Summary} {rest : List (Nat × List Cond × Summary)} :
    ∀ {pre : List Summary} {gs : List (List Summary × SVal × Bool)}
      {ps₀ : List (Nat × List Cond × Summary)}
        {accs : List (Kernel.FootBuf × Option Kernel.FootScalar)},
      Kernel.pathAccs P fn fuel pre gs (ps₀ ++ (l, ds, S) :: rest) = some accs →
      ∀ x ∈ S.effs, ∃ o, Kernel.effAt P fn fuel (S :: ((ps₀.map (·.2.2)).reverse ++ pre))
        (Kernel.guardsTo pre gs l ps₀) x = some o
  | pre, gs, [], accs, h, x, hx => by
    rw [List.nil_append, Kernel.pathAccs] at h
    split_ifs at h
    obtain ⟨here, hh, -⟩ := Option.bind_eq_some_iff.1 h
    obtain ⟨j, hj⟩ := List.mem_iff_getElem?.1 hx
    obtain ⟨o, ho, -⟩ := Kernel.getElem?_of_mapM hh hj
    exact ⟨o, by simpa only [List.map_nil, List.reverse_nil, List.nil_append, Kernel.guardsTo]
      using ho⟩
  | pre, gs, (l₀, ds₀, S₀) :: ps₀, accs, h, x, hx => by
    rw [List.cons_append, Kernel.pathAccs] at h
    split_ifs at h
    obtain ⟨here, -, h⟩ := Option.bind_eq_some_iff.1 h
    obtain ⟨more, hm, -⟩ := Option.bind_eq_some_iff.1 h
    have e : (ps₀ ++ (l, ds, S) :: rest).head?.map (·.1) =
        some ((ps₀.head?.map (·.1)).getD l) := by
      cases ps₀ <;> rfl
    rw [e] at hm
    simpa only [Kernel.guardsTo, List.map_cons, List.reverse_cons, List.append_assoc,
      List.singleton_append] using Kernel.pathAccs_effAcc hm x hx

/-- **An effect read as no access is a load of a `byval` copy**: for every program `P`, kernel
`fn`, fuel, context, guards and effect `x` that `Kernel.effAcc` reads as `some none`, `x` is a
load through an operand that resolves to a register `r` of the path's start naming a parameter
`q` (`Kernel.paramOf`), at a plain load statement that `Kernel.copyLoad` accepts for `q`. -/
theorem Kernel.effAcc_none {P : Program} {fn : Func} {fuel : Nat} {ctx : List Summary}
    {gs : List (List Summary × SVal × Bool)} {x : SEff}
    (h : Kernel.effAcc P fn fuel ctx gs x = some none) :
    ∃ lbl pc p r i q d t sp o al md, x = .load lbl pc p ∧
      Kernel.resolve fuel ctx p = some (.inl r) ∧ Kernel.paramOf fn r = some i ∧
      fn.params[i]? = some q ∧
      fn.stmtAt lbl pc = some ⟨d, .load false t (.mk (.ptr sp) o) al, md⟩ ∧
      Kernel.copyLoad P.layout q t sp al md = true := by
  unfold Kernel.effAcc at h
  split at h
  · rename_i lbl pc p
    split at h
    · rename_i r hr
      split at h
      · rename_i q d t sp o al md hq hs
        split at h
        · rename_i hc
          obtain ⟨i, hi, hq'⟩ := Option.bind_eq_some_iff.1 hq
          exact ⟨lbl, pc, p, r, i, q, d, t, sp, o, al, md, rfl, hr, hi, hq', hs, hc⟩
        · cases h
      · cases h
    · split at h
      · obtain ⟨a, -, he⟩ := Option.map_eq_some_iff.1 h
        cases he
      · cases h
  · split at h
    · obtain ⟨a, -, he⟩ := Option.map_eq_some_iff.1 h
      cases he
    · cases h
  · cases h

/-- **An effect read as an access is a plain load or store at it**: for every program `P`, kernel
`fn`, fuel, context `ctx`, guards `gs` and effect `x` that `Kernel.effAcc` reads as the access
`(e, s)`, `x` is a load at a plain load statement whose access `Kernel.accOf` gives with the
statement's `!invariant.load` flag, or a store at a plain store statement whose access it gives
as a write. -/
theorem Kernel.effAcc_acc {P : Program} {fn : Func} {fuel : Nat} {ctx : List Summary}
    {gs : List (List Summary × SVal × Bool)} {x : SEff} {e : Kernel.FootBuf}
    {s : Option Kernel.FootScalar} (h : Kernel.effAcc P fn fuel ctx gs x = some (some (e, s))) :
    (∃ lbl pc p d t sp o al md, x = .load lbl pc p ∧
      fn.stmtAt lbl pc = some ⟨d, .load false t (.mk (.ptr sp) o) al, md⟩ ∧
      Kernel.accOf P fn fuel ctx gs false (md.any (·.1 == "invariant.load")) t sp al p =
        some (e, s)) ∨
    ∃ lbl pc v p d t tv sp o al md, x = .store lbl pc v p ∧
      fn.stmtAt lbl pc = some ⟨d, .store false ⟨t, tv⟩ (.mk (.ptr sp) o) al, md⟩ ∧
      Kernel.accOf P fn fuel ctx gs true false t sp al p = some (e, s) := by
  unfold Kernel.effAcc at h
  split at h
  · rename_i lbl pc p
    split at h
    · split at h
      · split at h
        · cases h
        · cases h
      · cases h
    · split at h
      · rename_i d t sp o al md hs
        obtain ⟨a, ha, he⟩ := Option.map_eq_some_iff.1 h
        cases he
        exact .inl ⟨lbl, pc, p, d, t, sp, o, al, md, rfl, hs, ha⟩
      · cases h
  · rename_i lbl pc v p
    split at h
    · rename_i d t tv sp o al md hs
      obtain ⟨a, ha, he⟩ := Option.map_eq_some_iff.1 h
      cases he
      exact .inr ⟨lbl, pc, v, p, d, t, tv, sp, o, al, md, rfl, hs, ha⟩
    · cases h
  · cases h

/-- **An effect read as an access is a plain load or store, at an index or at a base**: for every
program `P`, kernel `fn`, fuel, context `ctx`, guards `gs` and effect `x` that `Kernel.effAt` reads
as the access `(e, s)`, `x` is a load at a plain load statement or a store at a plain store
statement (`Kernel.effAcc_acc`, `Kernel.baseEff_acc`) whose access `Kernel.accOf` gives, or, with
no scalar, `Kernel.baseAcc` gives at a pointer `Kernel.effBase` reads. -/
theorem Kernel.effAt_acc {P : Program} {fn : Func} {fuel : Nat} {ctx : List Summary}
    {gs : List (List Summary × SVal × Bool)} {x : SEff} {e : Kernel.FootBuf}
    {s : Option Kernel.FootScalar} (h : Kernel.effAt P fn fuel ctx gs x = some (some (e, s))) :
    (∃ lbl pc p d t sp o al md, x = .load lbl pc p ∧
      fn.stmtAt lbl pc = some ⟨d, .load false t (.mk (.ptr sp) o) al, md⟩ ∧
      (Kernel.accOf P fn fuel ctx gs false (md.any (·.1 == "invariant.load")) t sp al p =
        some (e, s) ∨ s = none ∧
        Kernel.baseAcc P fn fuel ctx false (md.any (·.1 == "invariant.load")) t sp al p =
          some e ∧ Kernel.effBase P.layout fn fuel ctx x = true)) ∨
    ∃ lbl pc v p d t tv sp o al md, x = .store lbl pc v p ∧
      fn.stmtAt lbl pc = some ⟨d, .store false ⟨t, tv⟩ (.mk (.ptr sp) o) al, md⟩ ∧
      (Kernel.accOf P fn fuel ctx gs true false t sp al p = some (e, s) ∨ s = none ∧
        Kernel.baseAcc P fn fuel ctx true false t sp al p = some e ∧
        Kernel.effBase P.layout fn fuel ctx x = true) := by
  rcases Kernel.effAt_cases h with h | ⟨e', he, hb⟩
  · rcases Kernel.effAcc_acc h with ⟨lbl, pc, p, d, t, sp, o, al, md, rfl, hs, ha⟩ |
      ⟨lbl, pc, v, p, d, t, tv, sp, o, al, md, rfl, hs, ha⟩
    · exact .inl ⟨lbl, pc, p, d, t, sp, o, al, md, rfl, hs, .inl ha⟩
    · exact .inr ⟨lbl, pc, v, p, d, t, tv, sp, o, al, md, rfl, hs, .inl ha⟩
  · simp only [Option.some.injEq, Prod.mk.injEq] at he
    obtain ⟨rfl, rfl⟩ := he
    have hbx := Kernel.baseEff_base hb
    rcases Kernel.baseEff_acc hb with ⟨lbl, pc, p, d, t, sp, o, al, md, rfl, hs, ha⟩ |
      ⟨lbl, pc, v, p, d, t, tv, sp, o, al, md, rfl, hs, ha⟩
    · exact .inl ⟨lbl, pc, p, d, t, sp, o, al, md, rfl, hs, .inr ⟨rfl, ha, hbx⟩⟩
    · exact .inr ⟨lbl, pc, v, p, d, t, tv, sp, o, al, md, rfl, hs, .inr ⟨rfl, ha, hbx⟩⟩

/-- **A `getelementptr` node with a value**: for every valuation `V`, table `ns`, number `j`,
label, statement number and operands `base` and `idx`, if the node `SNode.gep lbl pc base idx`
has value `w` on the values of the first `j` nodes of `ns`, its statement is a one-index
`getelementptr`, `idx` and `base` have values on the whole table's, and the node has `w` there
too (`SVal.eval_take_ok`). -/
theorem SNode.eval_gep_ok {V : Valuation} {ns : List SNode} {j lbl pc : Nat} {base idx : SVal}
    {w : Val} (h : (SNode.gep lbl pc base idx).eval V (vals V (ns.take j)) = .ok w) :
    (∃ dst fl src a pv ix md,
      V.stmt lbl pc = some ⟨dst, .gep fl src (.mk (.ptr a) pv) [ix], md⟩) ∧
    (∃ x, idx.eval V (vals V ns) = .ok x) ∧ (∃ x, base.eval V (vals V ns) = .ok x) ∧
    (SNode.gep lbl pc base idx).eval V (vals V ns) = .ok w := by
  simp only [SNode.eval] at h ⊢
  split at h
  · rename_i dst fl src a pv ix md hs
    rw [hs]
    cases hi : idx.eval V (vals V (ns.take j)) with
    | error e => rw [hi] at h; cases h
    | ok xi =>
      cases hb : base.eval V (vals V (ns.take j)) with
      | error e => rw [hi, hb] at h; cases h
      | ok xb =>
        rw [hi, hb] at h
        refine ⟨⟨dst, fl, src, a, pv, ix, md, rfl⟩, ⟨xi, SVal.eval_take_ok hi⟩,
          ⟨xb, SVal.eval_take_ok hb⟩, ?_⟩
        simp only [SVal.eval_take_ok hi, SVal.eval_take_ok hb]
        exact h
  · cases h

/-- **An `extractvalue` node with a value**, for every valuation `V`, table `ns`, number `j`,
indices and operand `a`: if `SNode.extract is a` has value `w` on the values of the first `j`
nodes of `ns`, `a` has a value `x` on the whole table's and `extractV x is` is `w`. -/
theorem SNode.eval_extract_ok {V : Valuation} {ns : List SNode} {j : Nat} {is : List Nat}
    {a : SVal} {w : Val} (h : (SNode.extract is a).eval V (vals V (ns.take j)) = .ok w) :
    ∃ x, a.eval V (vals V ns) = .ok x ∧ extractV x is = .ok w := by
  simp only [SNode.eval] at h
  cases ha : a.eval V (vals V (ns.take j)) with
  | error e => rw [ha] at h; cases h
  | ok x =>
    rw [ha] at h
    exact ⟨x, SVal.eval_take_ok ha, h⟩

/-- **An operand of a one-block context resolving to a register is that register**: for every
fuel, summary `S`, operand `p` and register `r`, if `Kernel.resolve` at the context `[S]` gives
`.inl r`, `p` is `.reg r`. -/
theorem Kernel.resolve_single {fuel : Nat} {S : Summary} {p : SVal} {r : Nat}
    (h : Kernel.resolve fuel [S] p = some (.inl r)) : p = .reg r := by
  cases fuel with
  | zero => cases p <;> simp [Kernel.resolve] at h
  | succ n => cases p <;> simp [Kernel.resolve, Kernel.chaseReg] at h ⊢; exact h

/-- **The parameter a register names**: for every kernel `fn`, register `r`, number `i` and
parameter `q` at `i`, if `Kernel.paramOf fn r` is `i`, `q` is named `r` and no parameter before
it is. -/
theorem Kernel.paramOf_some {fn : Func} {r i : Nat} {q : Param}
    (hq : Kernel.paramOf fn r = some i) (hp : fn.params[i]? = some q) :
    q.name = some r ∧ (fn.params.take i).all (·.name != some r) = true := by
  obtain ⟨hlt, hname, hbefore⟩ := List.findIdx?_eq_some_iff_getElem.1 hq
  have hpe : fn.params[i] = q := by
    rw [List.getElem?_eq_some_iff] at hp
    exact hp.2
  refine ⟨by rw [← hpe]; simpa using hname, ?_⟩
  rw [List.all_eq_true]
  intro x hx
  obtain ⟨j, hj, rfl⟩ := List.getElem_of_mem hx
  rw [List.length_take] at hj
  have hji : j < i := by omega
  have := hbefore j hji
  simpa [List.getElem_take] using this

/-- **A pointer parameter has no `byval`**: for every parameter `p` that `Param.pointer` reads as
a pointer, `p.byval?` is none. -/
theorem _root_.MojoProof.LLVM.Param.byval_of_pointer {p : Param} (h : p.pointer = true) :
    p.byval? = none := by
  unfold Param.pointer at h
  unfold Param.byval?
  rw [List.findSome?_eq_none_iff]
  intro a ha
  simp only [Bool.and_eq_true, Bool.not_eq_true', List.any_eq_false] at h
  have := h.2 a ha
  split
  · rename_i t
    simp at this
  · rfl

/-- **A buffer parameter is no pointer parameter**: for every parameter `p` that `Param.buffer`
reads as a `byval` copy of a struct of a pointer, `Param.pointer` does not read it as a pointer. -/
theorem _root_.MojoProof.LLVM.Param.pointer_of_buffer {p : Param} (h : p.buffer = true) :
    p.pointer = false := by
  unfold Param.buffer at h
  obtain ⟨a, ha, hb⟩ := List.any_eq_true.1 h
  unfold Param.pointer
  apply Bool.eq_false_iff.2
  intro h'
  simp only [Bool.and_eq_true, Bool.not_eq_true', List.any_eq_false] at h'
  have := h'.2 a ha
  split at hb
  · simp at this
  · cases hb

/-- **A pointer parameter's argument naming a block is the pointer to it**: for every kernel
`fn`, arguments `args` and number `i` whose parameter `Param.pointer` reads as a pointer, if
`Kernel.argBlock` gives block `c` at `i`, argument `i` is the pointer to `c` at offset 0. -/
theorem Kernel.argBlock_ptr {fn : Func} {args : List Val} {i c : Nat}
    (h : Kernel.argBlock fn args i = some c) (hp : fn.params[i]?.any Param.pointer = true) :
    args[i]? = some (.ptr ⟨c, 0⟩) := by
  unfold Kernel.argBlock at h
  split at h
  · rename_i q p hq hv
    split_ifs at h with hc
    cases h
    rw [hv, ← hc.2]
  · rename_i q p ps hq hv
    split_ifs at h with hc
    rw [hq, Option.any_some, Param.pointer_of_buffer hc.1] at hp
    cases hp
  · cases h

/-- **A buffer parameter's argument naming a block is a struct of the pointer to it**: for every
kernel `fn`, arguments `args` and number `i` whose parameter `Param.buffer` reads as a `byval`
copy of a struct of a pointer, if `Kernel.argBlock` gives block `c` at `i`, argument `i` is an
aggregate whose first element is the pointer to `c` at offset 0. -/
theorem Kernel.argBlock_buf {fn : Func} {args : List Val} {i c : Nat}
    (h : Kernel.argBlock fn args i = some c) (hp : fn.params[i]?.any Param.buffer = true) :
    ∃ xs, args[i]? = some (.agg (.ptr ⟨c, 0⟩ :: xs)) := by
  unfold Kernel.argBlock at h
  split at h
  · rename_i q p hq hv
    split_ifs at h with hc
    rw [hq, Option.any_some] at hp
    rw [Param.pointer_of_buffer hp] at hc
    cases hc.1
  · rename_i q p ps hq hv
    split_ifs at h with hc
    cases h
    exact ⟨ps, by rw [hv, ← hc.2]⟩
  · cases h

/-- **The start installs each argument of a parameter without `byval`**: for every footprint `F`,
program `P`, kernel `fn`, launch, arguments `args` and memory `m` of `F.Pre`, address choice and
oracle whose start gives grid `g`, with `fn` the module's `ptx_kernel` definition of its name,
thread `k` of `g` with frame `f`, parameter `p` at `i` with no `byval`, argument `v` at `i` and
register `r` that names `p` (`Kernel.paramOf`): `r` holds `v` in `f` (`Kernel.launchArgs_kept` at
the memories that keep `m`'s blocks, with `Kernel.Foot.Pre`'s field `attrs`;
`Kernel.Foot.Pre.scalar_regs` at a scalar). -/
theorem Kernel.Foot.Pre.arg_regs {P : Program} {fn : Func} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid}
    {c : Nat → Ctx} (hP : F.Pre fn P.layout args m)
    (h : Grid.start P fn L args m ch oracle = .ok (g, c)) {k : Nat} (hk : k < g.threads.size)
    {f : Frame} (hf : (Grid.thread g k).frames = [f]) {i : Nat} {p : Param} {v : Val} {r : Nat}
    (hp : fn.params[i]? = some p) (hn : p.byval? = none) (hv : args[i]? = some v)
    (hq : Kernel.paramOf fn r = some i) (hfn : P.entry fn.name = some fn := by rfl) :
    f.regs r = some v := by
  obtain ⟨m₁, m₂, ws, t, hk₁, hl, ht, hg⟩ :=
    Kernel.start_args_at (R := m.KeepsBlocks) (fun h hk => Mem.KeepsBlocks.allocNext h hk)
      (Mem.KeepsBlocks.refl m) h hfn k hk
  obtain ⟨f', hf', hr⟩ := Thread.start_regs ht
  have e : f' = f := by
    simp only [Grid.thread, hg, hf'] at hf
    exact (List.cons.inj hf).1
  subst e
  obtain ⟨hpn, htake⟩ := Kernel.paramOf_some hq hp
  have hmem : (p, v) ∈ fn.params.zip args :=
    List.mem_of_getElem? (List.getElem?_zip_eq_some.2 ⟨hp, hv⟩)
  have hw := Kernel.launchArgs_kept hl hp hv hn fun m' hm' =>
    hP.attrs p _ hmem (Kernel.byval_none hn) m' (hk₁.trans hm')
  exact hr i p _ r hp hpn htake hw

/-- **The start installs each scalar's argument, a word below its bound**: for every program `P`,
kernel `fn`, list of paths and footprint `F` that `Kernel.footOf P fn paths` gives, arguments
`args` and memory `m` of `F.Pre`, launch, address choice and oracle whose start gives grid `g`,
with `fn` the module's `ptx_kernel` definition of its name, and thread `k` of `g` with frame `f`:
each scalar `s` of `F` has as its argument a word of `s`'s width below its bound
(`Kernel.Foot.Pre`'s field `scalars`) that every register naming `s`'s parameter holds in `f`
(`Kernel.footOf_scalar`, `Kernel.Foot.Pre.arg_regs`). The premise `hrs` of
`Kernel.xorCnt_cell` and `Kernel.xorQ_cell` at the start's frame, and, at one register, that of
`Kernel.Foot.Pre.bound_lt`. -/
theorem Kernel.Foot.Pre.scalar_args {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid}
    {c : Nat → Ctx} (hF : Kernel.footOf P fn paths = some F) (hP : F.Pre fn P.layout args m)
    (h : Grid.start P fn L args m ch oracle = .ok (g, c)) {k : Nat} (hk : k < g.threads.size)
    {f : Frame} (hf : (Grid.thread g k).frames = [f]) (hfn : P.entry fn.name = some fn := by rfl) :
    ∀ s ∈ F.scalars, ∃ v : BitVec s.width, args[s.param]? = some (.bits s.width v) ∧
      v.toNat < s.bound ∧ ∀ r, Kernel.paramOf fn r = some s.param →
        f.regs r = some (.bits s.width v) := by
  intro s hs
  obtain ⟨v, hv, hvb⟩ := hP.scalars s hs
  obtain ⟨p, hpq, hpb⟩ := Kernel.footOf_scalar hF hs
  exact ⟨v, hv, hvb, fun r hr => Kernel.Foot.Pre.arg_regs hP h hk hf hpq hpb hv hr hfn⟩

/-- **The start installs each integer parameter's argument**: for every program `P`, kernel `fn`,
list of paths and footprint `F` that `Kernel.footOf P fn paths` gives, arguments `args` and memory
`m` of `F.Pre`, launch, address choice and oracle whose start gives grid `g`, with `fn` the
module's `ptx_kernel` definition of its name, and thread `k` of `g` with frame `f`: every word a
register that names an integer parameter `q` of width `w` (`Kernel.paramOf`) holds in `f` is the
argument at `q`, of width `w`. The parameter has no `byval` (its argument passes `argOk` at a type
that is no pointer, the field `typed`), so the start installs its argument there
(`Kernel.Foot.Pre.arg_regs`). It is the premise `hreg` of `Kernel.idxUb_holds` at the start's
frame. -/
theorem Kernel.Foot.Pre.int_regs {P : Program} {fn : Func} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid}
    {c : Nat → Ctx} (hP : F.Pre fn P.layout args m)
    (h : Grid.start P fn L args m ch oracle = .ok (g, c)) {k : Nat} (hk : k < g.threads.size)
    {f : Frame} (hf : (Grid.thread g k).frames = [f]) (hfn : P.entry fn.name = some fn := by rfl) :
    ∀ r q w, Kernel.paramOf fn r = some q → (fn.params[q]?.map (·.ty)) = some (.int w) →
      ∀ w' (b : BitVec w'), f.regs r = some (.bits w' b) →
        args[q]? = some (.bits w' b) ∧ w' = w := by
  intro r q w hq hty w' b hr
  obtain ⟨p, hp, hpt⟩ := Option.map_eq_some_iff.1 hty
  obtain ⟨v, hv⟩ : ∃ v, args[q]? = some v := by
    have hi : q < args.length := hP.arity ▸ (List.getElem?_eq_some_iff.1 hp).1
    exact ⟨_, List.getElem?_eq_getElem hi⟩
  have hok := Func.checkArgs_ok hP.typed p v
    (List.mem_of_getElem? (List.getElem?_zip_eq_some.2 ⟨hp, hv⟩))
  simp [argOk, hpt] at hok
  obtain ⟨⟨hnb', hty'⟩, -⟩ := hok
  have hnb : p.byval? = none := by
    cases hb : p.byval? with
    | none => rfl
    | some t =>
      have h1 := hnb' _ (Kernel.byval_some hb)
      simp at h1
  have hreg := Kernel.Foot.Pre.arg_regs hP h hk hf hp hnb hv hq hfn
  rw [hr] at hreg
  cases hreg
  exact ⟨hv, by simpa [tyOk] using hty'⟩

/-- **A product extent's parameters are its factors**: for every list of parameters `qs`, the
parameters `Kernel.prodWords` reads of `Kernel.prodExt qs` are `qs`. -/
theorem Kernel.prodWords_prodExt (qs : List Nat) : Kernel.prodWords (Kernel.prodExt qs) = qs := by
  induction qs with
  | nil => rfl
  | cons q qs ih => exact congrArg (List.cons q) ih

/-- **A buffer's product count names factors**: for every footprint `F` and buffer `e` of `F`
whose extent is the product extent of parameters `qs` times a literal, each of `qs` is a product
factor of `F` (`Kernel.Foot.factors`). -/
theorem Kernel.Foot.factors_prod {F : Kernel.Foot} {e : Kernel.FootBuf} (he : e ∈ F.bufs)
    {qs : List Nat} {n : Nat} (hx : e.extent = .mul (Kernel.prodExt qs) (.const n)) :
    ∀ q ∈ qs, q ∈ F.factors := fun q hq => by
  simp only [Kernel.Foot.factors, List.mem_flatMap]
  refine ⟨e, he, ?_⟩
  rw [hx]
  show q ∈ Kernel.prodWords (Kernel.prodExt qs)
  rw [Kernel.prodWords_prodExt]
  exact hq

/-- **The start installs each factor's word**, for every program `P`, kernel `fn`, footprint
`F`, arguments `args` and memory `m` of its caller's side (`Kernel.Foot.Pre`), launch, address
choice and oracle whose start gives grid `g`, with `fn` the module's `ptx_kernel` definition of
its name, thread `k` of `g` with frame `f`, and product factors of `F` `qs`
(`Kernel.Foot.factors`) of type `i<w₀>`: each of `qs` has a word `v` of `w₀` bits as its
argument (the field `ints`; it has no `byval`, its argument passing `argOk` at a type that is no
pointer, the field `typed`) that the registers naming it hold in `f`
(`Kernel.Foot.Pre.arg_regs`). With `Kernel.prodParams_ty` it is the premise `hr` of
`Kernel.guardProd_lt` at the start's frame. Narrowed: at c0d39af3 it had no premise `hfac`. -/
theorem Kernel.Foot.Pre.prod_regs {P : Program} {fn : Func} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid}
    {c : Nat → Ctx} (hP : F.Pre fn P.layout args m)
    (h : Grid.start P fn L args m ch oracle = .ok (g, c)) {k : Nat} (hk : k < g.threads.size)
    {f : Frame} (hf : (Grid.thread g k).frames = [f]) {qs : List Nat} {w₀ : Nat}
    (hty : ∀ q ∈ qs, fn.params[q]?.map (·.ty) = some (.int w₀)) (hfac : ∀ q ∈ qs, q ∈ F.factors)
    (hfn : P.entry fn.name = some fn := by rfl) :
    ∀ q ∈ qs, ∃ v : BitVec w₀, args[q]? = some (.bits w₀ v) ∧
      ∀ r, Kernel.paramOf fn r = some q → f.regs r = some (.bits w₀ v) := by
  intro q hq
  obtain ⟨p, hp, hpt⟩ := Option.map_eq_some_iff.1 (hty q hq)
  obtain ⟨v, hv⟩ : ∃ v, args[q]? = some v := by
    have hi : q < args.length := hP.arity ▸ (List.getElem?_eq_some_iff.1 hp).1
    exact ⟨_, List.getElem?_eq_getElem hi⟩
  have hok := Func.checkArgs_ok hP.typed p v
    (List.mem_of_getElem? (List.getElem?_zip_eq_some.2 ⟨hp, hv⟩))
  simp [argOk, hpt] at hok
  obtain ⟨⟨hnb', -⟩, -⟩ := hok
  have hnb : p.byval? = none := by
    cases hb : p.byval? with
    | none => rfl
    | some t =>
      have h1 := hnb' _ (Kernel.byval_some hb)
      simp at h1
  obtain ⟨u, hu⟩ := hP.ints q (hfac q hq) p w₀ hp hpt hnb
  exact ⟨u, hu, fun r hr => Kernel.Foot.Pre.arg_regs hP h hk hf hp hnb hu hr hfn⟩

/-- **A thread's entry valuation at a start**: for every program `P`, kernel `fn` that is its
entry of its name, launch `L`, arguments, memory, address choice and oracle whose start gives
`(g, c)`, thread `k` of `g` with frame `f`, memory `M` and step count `n`: `k` is below the
launch's thread count, and thread `k`'s entry valuation on `M` (`Valuation.entry`) runs `fn` of
`P` as thread `k` in its environment `L.env k` with `f`'s registers (`Grid.start_ctx`,
`Kernel.start_frame_fn`). -/
theorem Kernel.start_entry {P : Program} {fn : Func} {L : Launch} {args : List Val} {m : Mem}
    {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx}
    (h : Grid.start P fn L args m ch oracle = .ok (g, c)) {k : Nat} (hk : k < g.threads.size)
    {f : Frame} (hf : (Grid.thread g k).frames = [f]) (M : Mem) (n : Nat)
    (hfn : P.entry fn.name = some fn := by rfl) :
    k < volume L.grid * volume L.block ∧ (Valuation.entry (c k) n M f).ctx.prog = P ∧
      (Valuation.entry (c k) n M f).fn = fn ∧ (Valuation.entry (c k) n M f).ctx.env = L.env k ∧
      (Valuation.entry (c k) n M f).ctx.who.thread = k ∧
      (Valuation.entry (c k) n M f).regs = f.regs := by
  obtain ⟨t, f', h1, h2, hfn', -⟩ := Kernel.start_frame_fn h hfn k hk
  have e : f' = f := by
    simp only [Grid.thread, h1, h2] at hf
    exact (List.cons.inj hf).1
  subst e
  obtain ⟨hPr, hwho, hE, -⟩ := Grid.start_ctx h k
  refine ⟨Grid.start_size h ▸ hk, hPr, hfn', hE, ?_, rfl⟩
  show (c k).who.thread = k
  rw [hwho]

/-- **A path of `footOf`'s that returns has no `phi`s**: for every program `P`, kernel `fn`, list
of paths, footprint `F` that `Kernel.footOf P fn paths` gives, path `(l, ds, S) :: q` of the list,
flag and valuation `V` at whose walk the path's last block exits with `ret`, no block of the path
exits with `phi`s (`Kernel.footOf_phi` before the last block; the last exits with `ret`). The
premise of `Kernel.nodeOf_lastWith`, `Kernel.resolve_lastWith` and `Kernel.indexKey_eval` on the
blocks of a path that `Kernel.Foot.Step` runs. -/
theorem Kernel.footOf_phi_ret {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot}
    (hF : Kernel.footOf P fn paths = some F) {l : Nat} {ds : List Cond} {S : Summary}
    {q : List (Nat × List Cond × Summary)} (hp : (l, ds, S) :: q ∈ paths) {contract : Bool}
    {V : Valuation} (hr : (V.lastWith contract l S q).2.2.exit = .ret) :
    ∀ b ∈ (l, ds, S) :: q, ∀ x d e, b.2.2.exit ≠ .phi x d e := by
  intro b hb x d e
  obtain ⟨pre, hpre⟩ := Valuation.lastWith_ctx contract V l ds S q
  have hl := congrArg List.head? hpre
  rw [List.head?_reverse, List.getLast?_map,
    List.getLast?_eq_some_getLast (List.cons_ne_nil (l, ds, S) q), List.head?_cons, Option.map_some,
    Option.some.injEq] at hl
  rw [← List.dropLast_append_getLast (List.cons_ne_nil (l, ds, S) q), List.mem_append,
    List.mem_singleton] at hb
  rcases hb with hb | rfl
  · exact Kernel.footOf_phi hF hp b hb x d e
  · rw [hl, hr]
    intro h
    cases h

/-- **The key of an index**: for every program `P`, kernel `fn`, fuel, valuation `V`, path
`(l, ds, S) :: ps` without `phi`s, operand `v` with key `k` (`Kernel.indexKey`, at the path's
context) and value at the path's last block: a global index `y` in 64 or in 32 bits
(`Kernel.isGidxAny`) of a prefix's context has key `k` (`Kernel.keyOf`): `v` itself, the operand
of the `trunc` under its `sext`, or the operand of its `zext` (`Kernel.nodeOf_lastWith`). The
premises `hy` and `hky` of `Kernel.Foot.Pre.taken_lt`. -/
theorem Kernel.indexKey_gidx {P : Program} {fn : Func} {fuel : Nat} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) {v : SVal}
    {k : Nat ⊕ (Nat × SVal)} {tw : Option Nat}
    (h : Kernel.indexKey P fn fuel (((l, ds, S) :: ps).map (·.2.2)).reverse v = some (k, tw))
    {w : Val} (hw : v.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) = .ok w) :
    ∃ ps₂ y, ps₂ <+: ps ∧
      Kernel.isGidxAny P fn fuel (((l, ds, S) :: ps₂).map (·.2.2)).reverse y = true ∧
      Kernel.keyOf fuel (((l, ds, S) :: ps₂).map (·.2.2)).reverse y = some k := by
  have hxq : ∀ {qs : List (Nat × List Cond × Summary)}, qs <+: ps →
      ∀ b ∈ (l, ds, S) :: qs, ∀ x d e, b.2.2.exit ≠ .phi x d e := fun hq b hb =>
    hx b (by
      rcases List.mem_cons.1 hb with h | h
      · exact h ▸ List.mem_cons_self
      · exact List.mem_cons_of_mem _ (hq.subset h))
  have self : (if Kernel.isGidx P fn fuel (((l, ds, S) :: ps).map (·.2.2)).reverse v then
      (Kernel.keyOf fuel (((l, ds, S) :: ps).map (·.2.2)).reverse v).map (·, none) else none) =
        some (k, tw) → ∃ ps₂ y, ps₂ <+: ps ∧
      Kernel.isGidxAny P fn fuel (((l, ds, S) :: ps₂).map (·.2.2)).reverse y = true ∧
      Kernel.keyOf fuel (((l, ds, S) :: ps₂).map (·.2.2)).reverse y = some k := by
    intro h
    split at h
    next hg =>
      obtain ⟨k', hk', hk⟩ := Option.map_eq_some_iff.1 h
      simp only [Prod.mk.injEq] at hk
      obtain ⟨rfl, -⟩ := hk
      exact ⟨ps, v, List.prefix_refl _, Bool.or_eq_true_iff.2 (.inl hg), hk'⟩
    next => cases h
  unfold Kernel.indexKey at h
  dsimp only at h
  split at h
  next ctx₁ a h1 =>
    split at h
    next ctx₂ t x h2 =>
      split at h
      next hg =>
        obtain ⟨k', hk', hk⟩ := Option.map_eq_some_iff.1 h
        simp only [Prod.mk.injEq] at hk
        obtain ⟨rfl, -⟩ := hk
        obtain ⟨q₁, j₁, hq₁, hc₁, hv₁⟩ := Kernel.nodeOf_lastWith hx h1 hw
        obtain ⟨y, hay, -⟩ := SNode.eval_cast_ok hv₁
        subst hc₁
        obtain ⟨q₂, -, hq₂, hc₂, -⟩ := Kernel.nodeOf_lastWith (hxq hq₁) h2 hay
        subst hc₂
        exact ⟨q₂, x, hq₂.trans hq₁, Bool.or_eq_true_iff.2 (.inl hg), hk'⟩
      next => cases h
    next => exact self h
  next ctx₁ a h1 =>
    split at h
    next hg =>
      obtain ⟨k', hk', hk⟩ := Option.map_eq_some_iff.1 h
      simp only [Prod.mk.injEq] at hk
      obtain ⟨rfl, -⟩ := hk
      obtain ⟨q₁, j₁, hq₁, hc₁, -⟩ := Kernel.nodeOf_lastWith hx h1 hw
      subst hc₁
      exact ⟨q₁, a, hq₁, Bool.or_eq_true_iff.2 (.inr hg), hk'⟩
    next => exact self h
  next => exact self h

/-- **A buffer covers an access**: buffer `e` has access `b`'s parameter, extent, alignment and
space, writes where `b` writes, is `!invariant.load` where `b` is, reads where `b` reads and has
`b`'s partner (`Kernel.FootBuf`'s field `xor`). -/
def _root_.MojoProof.Sem.Kernel.FootBuf.Covers (b e : Kernel.FootBuf) : Prop :=
  e.param = b.param ∧ e.extent = b.extent ∧ e.align = b.align ∧ e.space = b.space ∧
    (b.writes = true → e.writes = true) ∧ (b.inv = true → e.inv = true) ∧
    (b.reads = true → e.reads = true) ∧ e.xor = b.xor

/-- Every buffer covers itself. -/
theorem _root_.MojoProof.Sem.Kernel.FootBuf.Covers.refl (b : Kernel.FootBuf) : b.Covers b :=
  ⟨rfl, rfl, rfl, rfl, id, id, id, rfl⟩

/-- A buffer that covers a buffer covering an access covers the access. -/
theorem _root_.MojoProof.Sem.Kernel.FootBuf.Covers.trans {a b e : Kernel.FootBuf} (h₁ : a.Covers b)
    (h₂ : b.Covers e) : a.Covers e :=
  ⟨h₂.1.trans h₁.1, h₂.2.1.trans h₁.2.1, h₂.2.2.1.trans h₁.2.2.1, h₂.2.2.2.1.trans h₁.2.2.2.1,
    fun h => h₂.2.2.2.2.1 (h₁.2.2.2.2.1 h), fun h => h₂.2.2.2.2.2.1 (h₁.2.2.2.2.2.1 h),
    fun h => h₂.2.2.2.2.2.2.1 (h₁.2.2.2.2.2.2.1 h), h₂.2.2.2.2.2.2.2.trans h₁.2.2.2.2.2.2.2⟩

-- `Kernel.FootBuf.Covers`'s 0b79b783 form, without the partner.
example (b e : Kernel.FootBuf) (h : b.Covers e) :
    e.param = b.param ∧ e.extent = b.extent ∧ e.align = b.align ∧ e.space = b.space ∧
      (b.writes = true → e.writes = true) ∧ (b.inv = true → e.inv = true) ∧
      (b.reads = true → e.reads = true) :=
  ⟨h.1, h.2.1, h.2.2.1, h.2.2.2.1, h.2.2.2.2.1, h.2.2.2.2.2.1, h.2.2.2.2.2.2.1⟩

/-- **`Kernel.addBuf` keeps each buffer covered**: for every access `b` and buffers `es` it adds
to as `es'`, `b` and each buffer of `es` have a buffer of `es'` that covers them
(`Kernel.FootBuf.Covers`). -/
theorem Kernel.addBuf_covers {b : Kernel.FootBuf} :
    ∀ {es es' : List Kernel.FootBuf}, Kernel.addBuf b es = some es' →
      (∃ e ∈ es', b.Covers e) ∧ ∀ x ∈ es, ∃ e ∈ es', x.Covers e
  | [], es', h => by
    rw [Kernel.addBuf, Option.some.injEq] at h
    subst h
    exact ⟨⟨b, List.mem_singleton_self _, .refl b⟩, fun x hx => by cases hx⟩
  | e :: es, es', h => by
    rw [Kernel.addBuf] at h
    split_ifs at h with h1 h2
    · rw [Option.some.injEq] at h
      subst h
      obtain ⟨hx, ha, hs, hxo⟩ := h2
      refine ⟨⟨_, List.mem_cons_self, h1, hx, ha, hs, fun h => by simp [h],
        fun h => by simp [h], fun h => by simp [h], hxo⟩, fun x hx' => ?_⟩
      rcases List.mem_cons.1 hx' with rfl | hx'
      · exact ⟨_, List.mem_cons_self, rfl, rfl, rfl, rfl, fun h => by simp [h],
          fun h => by simp [h], fun h => by simp [h], rfl⟩
      · exact ⟨x, List.mem_cons_of_mem _ hx', .refl x⟩
    · obtain ⟨es₁, h₁, rfl⟩ := Option.map_eq_some_iff.1 h
      obtain ⟨⟨e₁, he₁, hc₁⟩, hes⟩ := Kernel.addBuf_covers h₁
      refine ⟨⟨e₁, List.mem_cons_of_mem _ he₁, hc₁⟩, fun x hx' => ?_⟩
      rcases List.mem_cons.1 hx' with rfl | hx'
      · exact ⟨x, List.mem_cons_self, .refl x⟩
      · obtain ⟨e₂, he₂, hc₂⟩ := hes x hx'
        exact ⟨e₂, List.mem_cons_of_mem _ he₂, hc₂⟩

/-- **Each access `footOf` collects has a buffer of the footprint that covers it**: for every
list of accesses whose fold by `Kernel.addBuf` from buffers `bs` gives `bs'`, each buffer of `bs`
and each access of the list has a buffer of `bs'` that covers it (`Kernel.FootBuf.Covers`). -/
theorem Kernel.addBuf_fold :
    ∀ {xs : List (Kernel.FootBuf × Option Kernel.FootScalar)} {bs bs' : List Kernel.FootBuf},
      xs.foldlM (fun bs a => Kernel.addBuf a.1 bs) bs = some bs' →
      (∀ x ∈ bs, ∃ e ∈ bs', x.Covers e) ∧ ∀ a ∈ xs, ∃ e ∈ bs', a.1.Covers e
  | [], bs, bs', h => by
    rw [List.foldlM_nil] at h
    cases h
    exact ⟨fun x hx => ⟨x, hx, .refl x⟩, fun a ha => by cases ha⟩
  | a :: xs, bs, bs', h => by
    rw [List.foldlM_cons] at h
    obtain ⟨bs₁, h₁, h⟩ := Option.bind_eq_some_iff.1 h
    obtain ⟨⟨e₁, he₁, hc₁⟩, hbs⟩ := Kernel.addBuf_covers h₁
    obtain ⟨hk, has⟩ := Kernel.addBuf_fold h
    refine ⟨fun x hx => ?_, fun a' ha' => ?_⟩
    · obtain ⟨e₂, he₂, hc₂⟩ := hbs x hx
      obtain ⟨e₃, he₃, hc₃⟩ := hk e₂ he₂
      exact ⟨e₃, he₃, hc₂.trans hc₃⟩
    · rcases List.mem_cons.1 ha' with rfl | ha'
      · obtain ⟨e₃, he₃, hc₃⟩ := hk e₁ he₁
        exact ⟨e₃, he₃, hc₁.trans hc₃⟩
      · exact has a' ha'


/-- **A buffer's root at a block of a path**: for every footprint `F`, program `P`, kernel `fn`
that is its entry of its name, launch, arguments `args` and memory `m` of `F.Pre`, start `(g, c)`,
thread `k` of `g` with frame `f`, memory `M` with each block of the start's memory that thread `k`
owns (`Kernel.Foot.Keeps`' first part), step count `n`, path `(l, ds, S) :: ps` without `phi`s
and operand `base` that `Kernel.bufBase` reads as parameter `i` at the path's context, whose
argument names block `cb` (`Kernel.argBlock`): if `base` has a value at the path's last block
(walked from thread `k`'s entry valuation on `M`), it is the pointer to `cb` at offset 0. A
pointer parameter's register holds its argument (`Kernel.Foot.Pre.arg_regs`,
`Kernel.argBlock_ptr`); a copy's `extractvalue 0` reads the first element of the struct the copy
holds (`Kernel.copyLoad_start`, at the path's first block, `Kernel.argBlock_buf`). The premises
that carry the weight are `hb` (`bufBase`'s cases, the copy's load in the first block and passing
`Kernel.copyLoad`) and `hM`. -/
theorem Kernel.Foot.Pre.root_at {P : Program} {fn : Func} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid}
    {c : Nat → Ctx} (hP : F.Pre fn P.layout args m)
    (h : Grid.start P fn L args m ch oracle = .ok (g, c)) {k : Nat} (hk : k < g.threads.size)
    {f : Frame} (hf : (Grid.thread g k).frames = [f]) {M : Mem}
    (hM : ∀ b x, g.mem.blocks b = some x → x.owner = .thread k → M.blocks b = some x) (n : Nat)
    {fuel l : Nat} {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) {base : SVal} {i cb : Nat}
    (hb : Kernel.bufBase P.layout fn fuel (((l, ds, S) :: ps).map (·.2.2)).reverse base =
      some i)
    (hc : Kernel.argBlock fn args i = some cb) {w : Val}
    (hw : base.eval ((Valuation.entry (c k) n M f).lastWith false l S ps).1
      (vals ((Valuation.entry (c k) n M f).lastWith false l S ps).1
        ((Valuation.entry (c k) n M f).lastWith false l S ps).2.2.nodes) = .ok w)
    (hfn : P.entry fn.name = some fn := by rfl) :
    w = .ptr ⟨cb, 0⟩ := by
  have hxq : ∀ {qs : List (Nat × List Cond × Summary)}, qs <+: ps →
      ∀ b ∈ (l, ds, S) :: qs, ∀ x d e, b.2.2.exit ≠ .phi x d e := fun hq b hb =>
    hx b (by
      rcases List.mem_cons.1 hb with h | h
      · exact h ▸ List.mem_cons_self
      · exact List.mem_cons_of_mem _ (hq.subset h))
  rcases Kernel.bufBase_some hb with ⟨r, hres, hq, hpt⟩ |
    ⟨ctx₁, a, ctx₂, lbl, pc, p, r, h1, h2, hres, hq, hbf, hlen, q, d, vol, t, sp, o, al, md, hpq,
      hs, hl, hal⟩
  · have hr := Kernel.resolve_lastWith (V := Valuation.entry (c k) n M f) (l := l) (ds := ds)
      (S := S) fuel hx base
    simp only [hres] at hr
    rw [hw] at hr
    have hv := Kernel.argBlock_ptr hc hpt
    obtain ⟨p, hp, hpp⟩ : ∃ p, fn.params[i]? = some p ∧ p.pointer = true := by
      cases hpi : fn.params[i]? with
      | none => rw [hpi] at hpt; cases hpt
      | some p => rw [hpi] at hpt; exact ⟨p, rfl, hpt⟩
    have hreg := Kernel.Foot.Pre.arg_regs hP h hk hf hp (Param.byval_of_pointer hpp) hv hq hfn
    have e : some w = f.regs r := hr
    rw [hreg] at e
    exact Option.some.inj e
  · obtain ⟨qs, j, hqs, hc₁, hv₁⟩ := Kernel.nodeOf_lastWith hx h1 hw
    obtain ⟨y, hay, hext⟩ := SNode.eval_extract_ok hv₁
    subst hc₁
    obtain ⟨qs', j', -, hc₂, hv₂⟩ := Kernel.nodeOf_lastWith (hxq hqs) h2 hay
    subst hc₂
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
        (((Valuation.entry (c k) n M f).lastWith false l S []).2.2.nodes.take j')) hfn
    have e := hld.symm.trans hv₂
    cases e
    have e' : (Except.ok (Val.ptr ⟨cb, 0⟩) : Except Fault Val) = .ok w := hext
    cases e'
    rfl

/-- **A buffer's block is of the global space in a memory of `Kernel.Foot.Keeps`**: for every
footprint `F` whose `F.Pre` holds at arguments `args` and memory `m`, start `(g, c)` from `m`, set
of threads `T`, memory `M` that keeps `g`'s memory for `F` at `T` (`Kernel.Foot.Keeps`) and
buffer `e` of `F` whose argument names block `cb`: `M`'s block `cb` is of space 1, as `m`'s is
(`Mem.Buffer`), the start keeps it (`Grid.start_blocks`) and `M` keeps all but its bytes. -/
theorem Kernel.Foot.Keeps.space {P : Program} {fn : Func} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid}
    {c : Nat → Ctx} (hP : F.Pre fn P.layout args m)
    (h : Grid.start P fn L args m ch oracle = .ok (g, c)) {T : Nat → Prop} {M : Mem}
    (hM : Kernel.Foot.Keeps F fn args g.mem T M) {e : Kernel.FootBuf} (he : e ∈ F.bufs)
    {cb : Nat} (hcb : Kernel.argBlock fn args e.param = some cb) :
    (M.blocks cb).map Block.space = some 1 := by
  obtain ⟨cb', hcb', ⟨xblk, hxblk, hsp, -⟩, -⟩ := hP.bufs e he
  rw [hcb, Option.some.injEq] at hcb'
  subst hcb'
  obtain ⟨bs, hMb, -⟩ := hM.2 e he cb hcb xblk (Grid.start_blocks h hxblk)
  rw [hMb]
  exact congrArg some hsp

/-- **A path without `alloca`'s keeps a block's space**: for every valuation `V` whose memory's
block `cb` is of space 1, label, summary and path whose summaries have no `alloca`'s effects,
the last block's entry memory's block `cb` (read through a pointer to it, `Mem.block`) is of
space 1 (`Valuation.lastWith_shape`: a block's shape includes its space). -/
theorem Kernel.lastWith_space {V : Valuation} {cb : Nat}
    (hV : (V.mem.blocks cb).map Block.space = some 1) (l : Nat) (S : Summary)
    (ps : List (Nat × List Cond × Summary)) (hS : SEff.allocates S.effs = false)
    (hps : ∀ x ∈ ps, SEff.allocates x.2.2.effs = false) :
    ((V.lastWith false l S ps).1.mem.block ⟨cb, 0⟩).map Block.space = some 1 := by
  have e := (Valuation.lastWith_shape false V l S ps hS hps).1 cb trivial
  have e₁ : ∀ o : Option Sem.Block, o.map Sem.Block.space = (o.map Sem.Block.shape).map Prod.fst :=
    fun o => by cases o <;> rfl
  show ((V.lastWith false l S ps).1.mem.blocks cb).map Block.space = some 1
  rw [e₁, ← e, ← e₁]
  exact hV

/-- **A buffer's base at a block of a path**: `Kernel.Foot.Pre.root_at` for every operand `base`
that `Kernel.bufParam` reads as parameter `i`, an `addrspacecast` between the generic and the
global spaces of a root among them (`Kernel.bufParam_cast`): at a path without `alloca`'s (`hS`,
`hps`) from a memory `M` whose block `cb` is of space 1 (`hsp`, `Kernel.Foot.Keeps.space`), the
block keeps its space (`Kernel.lastWith_space`) and the cast keeps the pointer at offset 0
(`castV_cast_base`; one of block 0 faults, `castV_cast_null`), so the pointer to `cb` at offset 0.
The premise that carries the weight is `hb`. -/
theorem Kernel.Foot.Pre.base_at {P : Program} {fn : Func} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid}
    {c : Nat → Ctx} (hP : F.Pre fn P.layout args m)
    (h : Grid.start P fn L args m ch oracle = .ok (g, c)) {k : Nat} (hk : k < g.threads.size)
    {f : Frame} (hf : (Grid.thread g k).frames = [f]) {M : Mem}
    (hM : ∀ b x, g.mem.blocks b = some x → x.owner = .thread k → M.blocks b = some x) (n : Nat)
    {fuel l : Nat} {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e) {base : SVal} {i cb : Nat}
    (hb : Kernel.bufParam P.layout fn fuel (((l, ds, S) :: ps).map (·.2.2)).reverse base =
      some i)
    (hc : Kernel.argBlock fn args i = some cb) (hS : SEff.allocates S.effs = false)
    (hps : ∀ x ∈ ps, SEff.allocates x.2.2.effs = false)
    (hsp : (M.blocks cb).map Block.space = some 1) {w : Val}
    (hw : base.eval ((Valuation.entry (c k) n M f).lastWith false l S ps).1
      (vals ((Valuation.entry (c k) n M f).lastWith false l S ps).1
        ((Valuation.entry (c k) n M f).lastWith false l S ps).2.2.nodes) = .ok w)
    (hfn : P.entry fn.name = some fn := by rfl) :
    w = .ptr ⟨cb, 0⟩ := by
  rcases Kernel.bufParam_cast hb with
    hb | ⟨ctx₁, lbl, pc, n', a, d, s, x, t, md, hn, hs, hsrc, ht, hb⟩
  · exact Kernel.Foot.Pre.root_at hP h hk hf hM n hx hb hc hw hfn
  · obtain ⟨qs, j, hqs, rfl, hv⟩ := Kernel.nodeOf_lastWith hx hn hw
    have hxq : ∀ b ∈ (l, ds, S) :: qs, ∀ x d e, b.2.2.exit ≠ .phi x d e := fun b hb' =>
      hx b (by
        rcases List.mem_cons.1 hb' with e | e
        · exact e ▸ List.mem_cons_self
        · exact List.mem_cons_of_mem _ (hqs.subset e))
    obtain ⟨-, hfn₁, -⟩ := Valuation.lastWith_k false (Valuation.entry (c k) n M f) l S qs
    obtain ⟨-, -, hfn', -⟩ := Kernel.start_entry h hk hf M n hfn
    rw [SNode.eval_castAt (Valuation.stmt_of_fn (hfn₁.trans hfn') hs)] at hv
    cases ha : a.eval ((Valuation.entry (c k) n M f).lastWith false l S qs).1
        (vals ((Valuation.entry (c k) n M f).lastWith false l S qs).1
          (((Valuation.entry (c k) n M f).lastWith false l S qs).2.2.nodes.take j)) with
    | error e => rw [ha] at hv; cases hv
    | ok y =>
      rw [ha] at hv
      obtain rfl := Kernel.Foot.Pre.root_at hP h hk hf hM n hxq hb hc (SVal.eval_take_ok ha) hfn
      simp only [bind, Except.bind] at hv
      by_cases h0 : cb = 0
      · rcases hsrc with rfl | rfl <;> rcases ht with rfl | rfl <;>
          rw [castV_cast_null (p := ⟨cb, 0⟩) (s := .ptr _) h0 rfl] at hv <;> cases hv
      · have hsp' := Kernel.lastWith_space (V := Valuation.entry (c k) n M f) hsp l S qs hS
          fun x hx => hps x (hqs.subset hx)
        rcases hsrc with rfl | rfl <;> rcases ht with rfl | rfl
        · rw [castV_cast_base (p := ⟨cb, 0⟩) (s := .ptr _) h0 rfl hsp' (.inl rfl) rfl
            (.inl rfl)] at hv
          cases hv
          rfl
        · rw [castV_cast_base (p := ⟨cb, 0⟩) (s := .ptr _) h0 rfl hsp' (.inr rfl) rfl
            (.inl rfl)] at hv
          cases hv
          rfl
        · rw [castV_cast_base (p := ⟨cb, 0⟩) (s := .ptr _) h0 rfl hsp' (.inl rfl) rfl
            (.inr rfl)] at hv
          cases hv
          rfl
        · rw [castV_cast_base (p := ⟨cb, 0⟩) (s := .ptr _) h0 rfl hsp' (.inr rfl) rfl
            (.inr rfl)] at hv
          cases hv
          rfl

/-- **Every effect of a block a path of `footOf`'s reaches is at its place**, for every
footprint: for every program `P`, kernel `fn` that is its entry of its name, list of paths and
footprint `F` that `Kernel.footOf P fn paths` gives, launch `L` of `F`'s launch test, paths
without `alloca`'s (`noAlloca`), arguments `args` and memory `m` of `F.Pre`, start `(g, c)`,
thread `k` of `g` with frame `f`, memory `M` of `Kernel.Foot.Keeps` at `(· = k)`, step count `n`,
path `(l, ds, S) :: q` of the list and prefix `qb` of `q` whose blocks, with `(l, ds, S)`, exit
without `phi`s and whose exits go to the next block from thread `k`'s entry valuation on `M`
(contract off; a walk's, `WalkWith.dests`, with the last block's conditions not asked): each
effect of the last block of `(l, ds, S) :: qb` (`Valuation.lastWith`) is at `F`'s place there
(`Kernel.Foot.EffAt`, width `Kernel.FootBuf.width`). A store, and a load of a block a written
buffer names, is in a written buffer's block at an element `Kernel.pairIx` gives from the thread's
cell `Kernel.cellOf` (not always the thread's flat number: at a literal stride thread 128 of
blocks of 128 has cell 256, MojoProofTest/FootFcrs.lean) and the buffer's partner (`e.xor`, its
scalar argument's word `Kernel.wordArg`): at a buffer with no partner the thread's cell `i`, at a
buffer with partner `s` the cell `i` or `i ^^^ s`, and then only when `i < i ^^^ s`. So with an
injective cell index each element of a written buffer is one thread's at most
(`Kernel.Foot.Excl.of_pair`), at its cell or at its partner; a store may be at the partner
(MojoProofTest/FootXor.lean's swap kernel). A load of a block no written buffer names (a read-only
buffer's or a `byval` copy's) is at its place at any offset: `Kernel.Foot.EffAt` asks of it only
that no written buffer names its block, so a read of a read-only buffer may be at any element of
the buffer, not the thread's cell or partner (MojoProof/Kernels/QrscfFoot.lean's transposed read).
The effects `footOf` reads (`Kernel.pathAccs_effAcc`): a load of a `byval` copy is through a pointer
to a block thread `k` owns (`Grid.start_arg`), which no buffer's argument names
(`Kernel.Foot.Pre.start_bufs`); an access of a buffer (`Kernel.accOf`) is through a `getelementptr`
of the buffer's base (`Kernel.Foot.Pre.base_at`) at the thread's index (`Kernel.indexKey_eval`),
below the count of the guard the path takes (`Kernel.guardsTo_mem`, `Valuation.taken_at_dests`,
`Kernel.Foot.Pre.taken_lt`), and below its partner when the guards give one (`Kernel.xorQ_cell`),
or at that index xor the partner, above it and below the count (`Kernel.xorCnt_cell`), or, for a
read-only buffer, at a 64-bit word below the guard's count (`Kernel.idxCnt_eval`); so at that
element times its type's stored size into the buffer's block (`Kernel.Foot.Pre.gep_node`, its
64-bit pointers below `2 ^ 63` by `F.Pre`'s field `nowrap`), at a buffer of `F` that covers it
(`Kernel.addBuf_fold`). A load of a buffer `F` does not write names a block no written buffer
names (`F.Pre`'s field `apart`); a load of a written buffer has no `!invariant.load`
(`Kernel.footOf_inv`). The premises that carry the weight are `hF` (the offsets), `hP`, `hM` and
`hd`. It reads the places only, not the values loaded or stored, and no obligation of the
summaries, so it holds at a block whose conditions `PathGuard` asks. -/
theorem Kernel.Foot.effAt_reach {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid}
    {c : Nat → Ctx} (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : noAlloca paths = true) (hP : F.Pre fn P.layout args m)
    (h : Grid.start P fn L args m ch oracle = .ok (g, c)) {k : Nat} (hk : k < g.threads.size)
    {f : Frame} (hf : (Grid.thread g k).frames = [f]) {M : Mem}
    (hM : Kernel.Foot.Keeps F fn args g.mem (· = k) M) (n : Nat) {l : Nat} {ds : List Cond}
    {S : Summary} {q : List (Nat × List Cond × Summary)} (hp : (l, ds, S) :: q ∈ paths)
    {qb : List (Nat × List Cond × Summary)} (hqb : qb <+: q)
    (hx : ∀ b ∈ (l, ds, S) :: qb, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (hd : ∀ qs y, qs ++ [y] <+: qb →
      ((Valuation.entry (c k) n M f).lastWith false l S qs).2.2.exit.dest
        ((Valuation.entry (c k) n M f).lastWith false l S qs).1
        (vals ((Valuation.entry (c k) n M f).lastWith false l S qs).1
          ((Valuation.entry (c k) n M f).lastWith false l S qs).2.2.nodes) = some y.1)
    (hfn : P.entry fn.name = some fn := by rfl) :
    ∀ x ∈ ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.effs,
      Kernel.Foot.EffAt F fn args
        (Kernel.pairIx (fun _ => Kernel.cellOf fn L) fun e => e.xor.map (Kernel.wordArg args))
        Kernel.FootBuf.width ((Valuation.entry (c k) n M f).lastWith false l S qb).1
        (vals ((Valuation.entry (c k) n M f).lastWith false l S qb).1
          ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.nodes) x := by
  have hxq : ∀ {qs : List (Nat × List Cond × Summary)}, qs <+: qb →
      ∀ b ∈ (l, ds, S) :: qs, ∀ x d e, b.2.2.exit ≠ .phi x d e := fun hq b hb =>
    hx b (by
      rcases List.mem_cons.1 hb with h | h
      · exact h ▸ List.mem_cons_self
      · exact List.mem_cons_of_mem _ (hq.subset h))
  have hal : ∀ {qs : List (Nat × List Cond × Summary)}, qs <+: q →
      ∀ x ∈ qs, SEff.allocates x.2.2.effs = false := fun hq x hx =>
    noAlloca_mem hn hp x (List.mem_cons_of_mem _ (hq.subset hx))
  have hS : SEff.allocates S.effs = false := noAlloca_mem hn hp _ List.mem_cons_self
  obtain ⟨hkn, hPr, hfnV, hE, hwho, -⟩ := Kernel.start_entry h hk hf M n hfn
  have hrs' : ∀ s ∈ F.scalars, ∃ v : BitVec s.width, args[s.param]? = some (.bits s.width v) ∧
      v.toNat < s.bound ∧ ∀ r, Kernel.paramOf fn r = some s.param →
        (Valuation.entry (c k) n M f).regs r = some (.bits s.width v) :=
    Kernel.Foot.Pre.scalar_args hF hP h hk hf hfn
  have hrs : ∀ s ∈ F.scalars, ∀ r, Kernel.paramOf fn r = some s.param →
      ∃ v : BitVec s.width, args[s.param]? = some (.bits s.width v) ∧ v.toNat < s.bound ∧
        (Valuation.entry (c k) n M f).regs r = some (.bits s.width v) := fun s hs r hr =>
    let ⟨v, hv, hvb, hvr⟩ := hrs' s hs
    ⟨v, hv, hvb, hvr r hr⟩
  obtain ⟨accs, h1, h2, h3, -⟩ := Kernel.footOf_some hF
  obtain ⟨j₀, hj₀⟩ := List.mem_iff_getElem?.1 hp
  obtain ⟨ap, hap, hapj⟩ := Kernel.getElem?_of_mapM h1 hj₀
  have hapm : ap ∈ accs := List.mem_of_getElem? hapj
  have hap' : Kernel.pathAccs P fn (((l, ds, S) :: q).length + 1) [] [] ((l, ds, S) :: q) =
      some ap := hap
  have hone := Kernel.footOf_one_written hF hL hp
  generalize ((l, ds, S) :: q).length + 1 = fuel at hap' hone
  obtain ⟨-, hcov⟩ := Kernel.addBuf_fold h2
  intro x hxb
  have ⟨rest, hrest⟩ := hqb
  obtain ⟨ps₀, ⟨lb, dsb, Sb⟩, hsplit⟩ : ∃ ps₀ y, (l, ds, S) :: qb = ps₀ ++ [y] :=
    ⟨_, _, (List.dropLast_append_getLast (List.cons_ne_nil _ _)).symm⟩
  have hctx : Sb :: ((ps₀.map (·.2.2)).reverse ++ []) =
      (((l, ds, S) :: qb).map (·.2.2)).reverse := by
    rw [hsplit]
    simp only [List.append_nil, List.map_append, List.map_cons, List.map_nil,
      List.reverse_append, List.reverse_cons, List.reverse_nil, List.nil_append,
      List.singleton_append]
  have hSb : ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2 = Sb := by
    obtain ⟨pre, hpre⟩ := Valuation.lastWith_ctx false (Valuation.entry (c k) n M f) l ds S qb
    rw [← hctx, List.cons.injEq] at hpre
    exact hpre.1.symm
  have hpath : (l, ds, S) :: q = ps₀ ++ (lb, dsb, Sb) :: rest := by
    rw [← hrest, ← List.cons_append, hsplit, List.append_assoc, List.singleton_append]
  rw [hpath] at hap' hone
  rw [hSb] at hxb
  obtain ⟨jx, hjx⟩ := List.mem_iff_getElem?.1 hxb
  obtain ⟨o, ho⟩ := Kernel.pathAccs_effAcc hap' x hxb
  obtain ⟨hkb, hfnb, -⟩ := Valuation.lastWith_k false (Valuation.entry (c k) n M f) l S qb
  have hfnb' : ((Valuation.entry (c k) n M f).lastWith false l S qb).1.fn = fn := hfnb.trans hfnV
  -- the place of an access `footOf` reads
  have place : ∀ {e₀ : Kernel.FootBuf} {s : Option Kernel.FootScalar} {st inv : Bool} {t : Ty}
      {sp : Nat} {al : Option Nat} {p : SVal},
      Kernel.effAt P fn fuel (Sb :: ((ps₀.map (·.2.2)).reverse ++ []))
        (Kernel.guardsTo [] [] lb ps₀) x = some (some (e₀, s)) →
      (Kernel.accOf P fn fuel (Sb :: ((ps₀.map (·.2.2)).reverse ++ []))
        (Kernel.guardsTo [] [] lb ps₀) st inv t sp al p = some (e₀, s) ∨ s = none ∧
        Kernel.baseAcc P fn fuel (Sb :: ((ps₀.map (·.2.2)).reverse ++ [])) st inv t sp al p =
          some e₀ ∧
        Kernel.effBase P.layout fn fuel (Sb :: ((ps₀.map (·.2.2)).reverse ++ [])) x = true) →
      ∀ y q₀, p.eval ((Valuation.entry (c k) n M f).lastWith false l S qb).1
        (vals ((Valuation.entry (c k) n M f).lastWith false l S qb).1
          ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.nodes) = .ok y →
      y.addr? = .ok q₀ →
      ∃ e ∈ F.bufs, e₀.Covers e ∧ Kernel.argBlock fn args e.param = some q₀.block ∧
        (e.writes = true → ∃ j,
          (Kernel.pairIx (fun _ => Kernel.cellOf fn L) fun e => e.xor.map (Kernel.wordArg args))
            e k j ∧ q₀.off = ((j * e.width : Nat) : Int)) ∧
        P.layout.stored t = e.width ∧ e₀.writes = st ∧ e₀.inv = inv := by
    intro e₀ s st inv t sp al p hacc ha y q₀ hpy hq₀
    have hmem : (e₀, s) ∈ accs.flatten :=
      List.mem_flatten.2 ⟨ap, hapm, Kernel.pathAccs_at hap' rfl hjx hacc⟩
    have hsF : ∀ s', s = some s' → s' ∈ F.scalars := by
      rintro s' rfl
      rw [h3, List.mem_append, List.mem_append, List.mem_eraseDups, List.mem_filterMap]
      exact Or.inl (Or.inl ⟨_, hmem, rfl⟩)
    obtain ⟨e, heF, hce⟩ := hcov _ hmem
    have ⟨hcp, hcx, _, hcs, _, _, _, hcxo⟩ := hce
    rcases ha with ha | ⟨rfl, hb, hbx⟩
    swap
    · -- an access at the buffer's base: its element 0, at the launch's one thread if written
      obtain ⟨_, i, -, -, -, -, -, -, hbp, rfl⟩ := Kernel.baseAcc_some hb
      obtain ⟨cb, hcb, -, -⟩ := hP.bufs e heF
      have hcb₀ : Kernel.argBlock fn args i = some cb := by rw [hcp] at hcb; exact hcb
      rw [hctx] at hbp
      have hbase := Kernel.Foot.Pre.base_at hP h hk hf (hM.1 k rfl) n hx hbp hcb₀ hS
        (hal hqb) (Kernel.Foot.Keeps.space hP h hM heF hcb) hpy hfn
      subst hbase
      have hq0 : (Except.ok ⟨cb, 0⟩ : Except Fault Ptr) = .ok q₀ := hq₀
      cases hq0
      have hwd : e.width = P.layout.stored t := by
        unfold Kernel.FootBuf.width
        rw [hcx]
      refine ⟨e, heF, hce, hcb, fun hw => ⟨0, ?_, by simp⟩, hwd.symm, rfl, rfl⟩
      -- the buffer is written: the launch's one thread
      have hk0 : k = 0 := by
        have hk' := hk
        rw [Grid.start_size h,
          hone (Kernel.pathBase_at hxb hbx) ⟨e, heF, hw, by rw [hcx]; rfl⟩] at hk'
        omega
      subst hk0
      exact (Kernel.pairIx_none (by simp [hcxo]) _ _).2 (by simp [Kernel.cellOf])
    obtain ⟨a, ctx₁, glbl, gpc, base, idx, res, fl, src, pv, ix, md, cnt, -, hsp, h64,
      hnd, hst, hpos, hsz, -, hbp, hro, hext, hesp, -, hiv, -⟩ := Kernel.accOf_some ha
    rw [hctx] at hnd
    obtain ⟨qs₁, j₁, hq₁, hc₁, hv₁⟩ := Kernel.nodeOf_lastWith hx hnd hpy
    subst hc₁
    obtain ⟨⟨dst', fl', src', a', pv', ix', md', hst'⟩, ⟨xi, hxi⟩, ⟨xb, hxb'⟩, hgep⟩ :=
      SNode.eval_gep_ok hv₁
    have hq₁q : qs₁ <+: q := hq₁.trans hqb
    obtain ⟨hk₁, hfn₁, -⟩ := Valuation.lastWith_k false (Valuation.entry (c k) n M f) l S qs₁
    have hst₁ := Valuation.stmt_of_fn (hfn₁.trans hfnV) hst
    rw [hst₁] at hst'
    cases hst'
    -- the buffer's block and its extent below `2 ^ 63`
    obtain ⟨cb, hcb, ⟨xblk, hxblk, -⟩, -⟩ := hP.bufs e heF
    obtain ⟨cb', hcb', hnw, -⟩ := hP.nowrap e heF
    rw [hcb, Option.some.injEq] at hcb'
    subst hcb'
    have hw64 : (P.layout.ptr e.space).1 = 64 := by rw [hcs, hesp]; exact h64
    have hpos' : 0 < P.layout.size src := hsz ▸ hpos
    have hex : e.extent = .mul cnt (.const (P.layout.size src)) := by
      rw [hcx, hext, hsz]
    rw [hex, hw64] at hnw
    simp only [Kernel.Extent.eval] at hnw
    have hc63 : cnt.eval args < 2 ^ 63 :=
      lt_of_le_of_lt (Nat.le_mul_of_pos_right _ hpos') hnw
    -- the index: the thread's cell below the guard's count, or a word below a bounded index's
    obtain ⟨ni, hxi', hlt, hwr, hoff⟩ : ∃ ni, xi = .bits 64 (BitVec.ofNat 64 ni) ∧
        ni < cnt.eval args ∧ e₀.writes = st ∧
        (e.writes = true →
          (Kernel.pairIx (fun _ => Kernel.cellOf fn L) fun e => e.xor.map (Kernel.wordArg args))
            e k ni) := by
      have hxor : e.writes = true → Kernel.xorQ P fn fuel (Kernel.guardsTo [] [] lb ps₀) = e₀.xor →
          (Kernel.pairIx (fun _ => Kernel.cellOf fn L) fun e => e.xor.map (Kernel.wordArg args))
            e k (Kernel.cellOf fn L k) := fun _ hxQ => by
        -- the thread's own cell, below its partner when the guards give one (`Kernel.xorQ`)
        rcases hxe : e.xor with _ | xq'
        · exact (Kernel.pairIx_none (by simp [hxe]) _ _).2 rfl
        · obtain ⟨s₀, hs₀, hsq⟩ := Kernel.footOf_xor_scalar hF e heF xq' hxe
          exact (Kernel.pairIx_some (s := Kernel.wordArg args xq') (by simp [hxe]) _ _).2
            ⟨Kernel.xorQ_cell hF hL hkn hx hPr hfnV hE hrs' (Kernel.guardsTo_hg hd hsplit)
              (hxQ.trans (hcxo.symm.trans hxe)) ⟨s₀, hs₀, hsq⟩, .inl rfl⟩
      rcases hro with ⟨kk, tw, hik, hfs, hwr, -, hxQ⟩ | ⟨B, hwW, hB, rfl, rfl, rfl, hwr, -⟩ |
        ⟨xq, sc, hxc, -, rfl, hwr, -, hxo⟩ | ⟨kk, qp, w₀, hik, -, hfp, rfl, rfl, hwr, -, hxQ⟩
      · obtain ⟨ps₂, yg, hp₂, hyg, hky⟩ := Kernel.indexKey_gidx (hxq hq₁) hik hxi
        obtain ⟨gd, hgd, hgc⟩ := List.exists_of_findSome?_eq_some hfs
        rcases Kernel.guardsTo_mem (ds := dsb) (S := Sb) gd hgd with hgd |
          ⟨ps₁, yy, zz, ps₃, c₀, hs₁, hty, rfl⟩
        · cases hgd
        obtain ⟨qs, hqs, hyy, hcq, hdest⟩ := Valuation.taken_at_dests hd (hsplit.trans hs₁)
        rw [List.append_nil, ← hcq] at hgc
        obtain ⟨hlt, hct⟩ := Kernel.Foot.Pre.bound_lt hF hL hP hkn hx hqs (hp₂.trans hq₁) hPr
          hfnV hE hyg hky hgc (by rw [hyy]; exact hty) hdest hsF hrs
        have htw : ∀ t, tw = some t → Kernel.cellOf fn L k < 2 ^ (t - 1) := fun t ht =>
          lt_of_lt_of_le hlt (hct t ht)
        refine ⟨_, Kernel.indexKey_eval hF hL hkn (hxq hq₁) hik htw hPr hfnV hE hxi, hlt, hwr,
          fun _ => ?_⟩
        -- the thread's own cell, below its partner when the guards give one (`Kernel.xorQ`)
        rcases hxe : e.xor with _ | xq'
        · exact (Kernel.pairIx_none (by simp [hxe]) _ _).2 rfl
        · obtain ⟨s₀, hs₀, hsq⟩ := Kernel.footOf_xor_scalar hF e heF xq' hxe
          exact (Kernel.pairIx_some (s := Kernel.wordArg args xq') (by simp [hxe]) _ _).2
            ⟨Kernel.xorQ_cell hF hL hkn hx hPr hfnV hE hrs' (Kernel.guardsTo_hg hd hsplit)
              (hxQ.symm.trans (hcxo.symm.trans hxe)) ⟨s₀, hs₀, hsq⟩, .inl rfl⟩
      · obtain ⟨bx, rfl⟩ := Kernel.wordW_eval hF hL hkn (sc := [])
          (fun _ _ _ _ h => by simp at h) hPr hfnV hE 64 (hxq hq₁)
          (fun h => absurd h Bool.false_ne_true) hwW hxi
        obtain ⟨hok, hcnt⟩ := Kernel.idxCnt_eval (B := B) (args := args)
          (lt_trans hc63 (by norm_num))
        have hH := Kernel.idxUb_holds hx hPr hfnV (Kernel.Foot.Pre.int_regs hP h hk hf hfn)
          (Kernel.guardsTo_hg hd hsplit) 64 hq₁ hB hok hxi
        refine ⟨bx.toNat, by simp, ?_, hwr, fun hw => ?_⟩
        · rw [hcnt]
          exact Nat.lt_succ_of_le (hH 64 bx rfl).2.1
        · have h1 := Kernel.footOf_writes hF e heF hw
          rw [hcx, hext, Kernel.guardExt_idxCnt] at h1
          cases h1
      · -- an access at the thread's partner cell, above its own
        obtain ⟨s₀, hs₀, hsq⟩ := Kernel.footOf_xor_scalar hF e heF xq (hcxo.trans hxo)
        obtain ⟨hni, hgt, hlt⟩ := Kernel.xorCnt_cell hF hL hkn hx hq₁ hPr hfnV hE hrs'
          (Kernel.guardsTo_hg hd hsplit) hxc (hsF sc rfl) ⟨s₀, hs₀, hsq⟩ hxi
        exact ⟨_, hni, hlt, hwr, fun _ => (Kernel.pairIx_some (s := Kernel.wordArg args xq)
          (by simp [hcxo, hxo]) _ _).2 ⟨hgt, .inr rfl⟩⟩
      · -- an access at a product guard: the cell below the product (`Kernel.guardProd_taken_lt`)
        obtain ⟨ps₂, yg, hp₂, hyg, hky⟩ := Kernel.indexKey_gidx (hxq hq₁) hik hxi
        obtain ⟨gd, hgd, hgc⟩ := List.exists_of_findSome?_eq_some hfp
        rcases Kernel.guardsTo_mem (ds := dsb) (S := Sb) gd hgd with hgd |
          ⟨ps₁, yy, zz, ps₃, c₀, hs₁, hty, rfl⟩
        · cases hgd
        obtain ⟨qs, hqs, hyy, hcq, hdest⟩ := Valuation.taken_at_dests hd (hsplit.trans hs₁)
        have hqty := Kernel.guardProd_ty hgc
        rw [List.append_nil, ← hcq] at hgc
        have hlt := Kernel.guardProd_taken_lt hF hL hkn hx hqs (hp₂.trans hq₁) hPr hfnV hE hyg
          hky hgc (by rw [hyy]; exact hty) hdest
          (Kernel.Foot.Pre.prod_regs hP h hk hf hqty (Kernel.Foot.factors_prod heF hex) hfn)
        exact ⟨_, Kernel.indexKey_eval hF hL hkn (hxq hq₁) hik (fun t ht => by cases ht) hPr hfnV
          hE hxi, hlt, hwr, fun hw => hxor hw hxQ.symm⟩
    subst hxi'
    -- the buffer's base and its shape
    have hcb₀ : Kernel.argBlock fn args e₀.param = some cb := by rw [← hcp]; exact hcb
    have hbase := Kernel.Foot.Pre.base_at hP h hk hf (hM.1 k rfl) n (hxq hq₁) hbp hcb₀ hS
      (hal hq₁q) (Kernel.Foot.Keeps.space hP h hM heF hcb) hxb' hfn
    subst hbase
    obtain ⟨bs, hMb, -⟩ := hM.2 e heF cb hcb xblk (Grid.start_blocks h hxblk)
    have hsh : m.SameShape (· = cb) (Valuation.entry (c k) n M f).mem := by
      rintro b rfl
      rw [Kernel.Foot.Pre.start_shape hP heF hcb h b rfl, Grid.start_blocks h hxblk]
      show _ = (M.blocks b).map Block.shape
      rw [hMb]
      rfl
    have hsh₁ := Kernel.lastWith_sameShape hsh false l S qs₁ hS (hal hq₁q)
    have hg := Kernel.Foot.Pre.gep_node hP heF hex hpos' (by rw [hcs, hesp]; exact hsp)
      (le_of_eq hw64.symm) hlt (lt_trans hlt hc63) (hfn₁.trans hfnV) (by rw [hk₁]; exact hPr)
      (by rw [hcs, hesp]; exact hst) hxi hcb hxb' hsh₁
    rw [hg] at hgep
    cases hgep
    have hq0 : (Except.ok ⟨cb, ((ni * P.layout.size src : Nat) : Int)⟩ :
        Except Fault Ptr) =
        .ok q₀ := hq₀
    cases hq0
    have hwd : e.width = P.layout.stored t := by
      unfold Kernel.FootBuf.width
      rw [hcx, hext]
    exact ⟨e, heF, hce, hcb, fun hw => ⟨ni, hoff hw, by rw [hwd, ← hsz]⟩, hwd.symm, hwr, hiv⟩
  rcases o with _ | ⟨e₀, s⟩
  · -- a load of a `byval` copy
    obtain ⟨lbl, pc, p, r, i, qq, d, t, sp, o', al, md, rfl, hres, hq, hpq, hs, hl⟩ :=
      Kernel.effAcc_none (Kernel.effAt_none ho)
    intro dst vol t' a pv al' md' hst y q₀ hpy hq₀
    refine .inl fun e he _ hcb => ?_
    rw [hctx] at hres
    have hrl := Kernel.resolve_lastWith (V := Valuation.entry (c k) n M f) (l := l) (ds := ds)
      (S := S) fuel hx p
    simp only [hres] at hrl
    rw [hpy] at hrl
    obtain ⟨hpn, hu⟩ := Kernel.paramOf_some hq hpq
    obtain ⟨v, hv⟩ : ∃ v, args[i]? = some v := by
      have hi : i < args.length := hP.arity ▸ (List.getElem?_eq_some_iff.1 hpq).1
      exact ⟨_, List.getElem?_eq_getElem hi⟩
    obtain ⟨w, hreg, hA⟩ := Grid.start_arg h hk hf hpq hv hpn hu hfn
    obtain ⟨bb, bs, rfl, -, -, -, hblk⟩ := hA.1 t (Kernel.copyLoad_whole hl).1
    have ey : some y = f.regs r := hrl
    rw [hreg, Option.some.injEq] at ey
    subst ey
    have hq0 : (Except.ok ⟨bb, 0⟩ : Except Fault Ptr) = .ok q₀ := hq₀
    cases hq0
    have ho := (Kernel.Foot.Pre.start_bufs hP h e he bb hcb _ hblk).1
    simp [byvalBlock] at ho
  · rcases Kernel.effAt_acc ho with ⟨lbl, pc, p, d, t, sp, o', al, md, rfl, hs, ha⟩ |
      ⟨lbl, pc, v, p, d, t, tv, sp, o', al, md, rfl, hs, ha⟩
    · -- a load of a buffer
      intro dst vol t' a pv al' md' hst y q₀ hpy hq₀
      rw [Valuation.stmt_of_fn hfnb' hs] at hst
      cases hst
      obtain ⟨e, heF, hce, hcb, hoff, hwd, -, hinv⟩ := place ho ha y q₀ hpy hq₀
      cases hwe : e.writes
      · refine .inl fun e' he' hw' hcb' => ?_
        have := List.inj_on_of_nodup_map hP.apart he' heF (hcb'.trans hcb.symm)
        subst this
        rw [hwe] at hw'
        cases hw'
      · refine .inr ⟨e, heF, hwe, hcb, ?_, by rw [hkb, hwho]; exact hoff hwe,
          by rw [hkb, hPr]; exact hwd⟩
        cases hmd : md.any (·.1 == "invariant.load")
        · rfl
        · have := Kernel.footOf_inv hF e heF (hce.2.2.2.2.2.1 (hinv.trans hmd))
          rw [hwe] at this
          cases this
    · -- a store to a buffer
      intro dst vol t' pv a pv' al' md' hst y q₀ hpy hq₀
      rw [Valuation.stmt_of_fn hfnb' hs] at hst
      cases hst
      obtain ⟨e, heF, hce, hcb, hoff, hwd, hwr, -⟩ := place ho ha y q₀ hpy hq₀
      exact ⟨e, heF, hce.2.2.2.2.1 hwr, hcb,
        by rw [hkb, hwho]; exact hoff (hce.2.2.2.2.1 hwr), by rw [hkb, hPr]; exact hwd⟩

-- `Kernel.Foot.effAt_reach`'s 7059b5af form at a kernel without a literal stride
-- (`Kernel.fnStride fn = none`), where a thread's cell is its number (`Kernel.cellOf_none`), its
-- index `fun _ => id` read as the thread's one element (`j = t`). With a
-- literal stride the old form is false: MojoProofTest/FootFcrs.lean gives thread 128 the cell 256
-- at a stride of 256 and blocks of 128. It holds at a footprint whose written buffers have no
-- partner (`hx0`; `Kernel.Foot.EffAt.unpair`); without `hx0` it is false since a store at a
-- partner cell: MojoProofTest/FootXor.lean's swap kernel writes the cell xor the partner.
example {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid}
    {c : Nat → Ctx} (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : noAlloca paths = true) (hP : F.Pre fn P.layout args m)
    (h : Grid.start P fn L args m ch oracle = .ok (g, c)) {k : Nat} (hk : k < g.threads.size)
    {f : Frame} (hf : (Grid.thread g k).frames = [f]) {M : Mem}
    (hM : Kernel.Foot.Keeps F fn args g.mem (· = k) M) (n : Nat) {l : Nat} {ds : List Cond}
    {S : Summary} {q : List (Nat × List Cond × Summary)} (hp : (l, ds, S) :: q ∈ paths)
    {qb : List (Nat × List Cond × Summary)} (hqb : qb <+: q)
    (hx : ∀ b ∈ (l, ds, S) :: qb, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (hd : ∀ qs y, qs ++ [y] <+: qb →
      ((Valuation.entry (c k) n M f).lastWith false l S qs).2.2.exit.dest
        ((Valuation.entry (c k) n M f).lastWith false l S qs).1
        (vals ((Valuation.entry (c k) n M f).lastWith false l S qs).1
          ((Valuation.entry (c k) n M f).lastWith false l S qs).2.2.nodes) = some y.1)
    (hfn : P.entry fn.name = some fn := by rfl)
    (hst : Kernel.fnStride fn = none) (hx0 : ∀ e ∈ F.bufs, e.writes = true → e.xor = none) :
    ∀ x ∈ ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.effs,
      Kernel.Foot.EffAt F fn args (fun _ t j => j = t) Kernel.FootBuf.width
        ((Valuation.entry (c k) n M f).lastWith false l S qb).1
        (vals ((Valuation.entry (c k) n M f).lastWith false l S qb).1
          ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.nodes) x := fun x hx' => by
  have h' := Kernel.Foot.EffAt.unpair (fun e he hw => by simp [hx0 e he hw])
    (Kernel.Foot.effAt_reach hF hL hn hP h hk hf hM n hp hqb hx hd hfn x hx')
  rwa [Kernel.cellOf_none L hst] at h'

/-- **Every effect of a path of `footOf`'s is at its place**, for every footprint: under
`Kernel.Foot.effAt_reach`'s premises but the prefix, at a path `(l, ds, S) :: q` of the list
that thread `k`'s entry valuation on `M` walks (`WalkWith`, contract off) to a last block that
exits with `ret`, each effect of each block of the walk (`Valuation.blocksWith`) is at `F`'s
place (`Kernel.Foot.EffAt`): `Kernel.Foot.effAt_reach` at the block's prefix, with the walk's
exits (`WalkWith.dests`) and no `phi`s (`Kernel.footOf_phi_ret`). -/
theorem Kernel.Foot.effAt_path {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid}
    {c : Nat → Ctx} (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : noAlloca paths = true) (hP : F.Pre fn P.layout args m)
    (h : Grid.start P fn L args m ch oracle = .ok (g, c)) {k : Nat} (hk : k < g.threads.size)
    {f : Frame} (hf : (Grid.thread g k).frames = [f]) {M : Mem}
    (hM : Kernel.Foot.Keeps F fn args g.mem (· = k) M) (n : Nat) {l : Nat} {ds : List Cond}
    {S : Summary} {q : List (Nat × List Cond × Summary)} (hp : (l, ds, S) :: q ∈ paths)
    (hw : WalkWith false (Valuation.entry (c k) n M f) ((l, ds, S) :: q))
    (hr : ((Valuation.entry (c k) n M f).lastWith false l S q).2.2.exit = .ret)
    (hfn : P.entry fn.name = some fn := by rfl) :
    ∀ b ∈ (Valuation.entry (c k) n M f).blocksWith false l S q, ∀ x ∈ b.2.2.effs,
      Kernel.Foot.EffAt F fn args
        (Kernel.pairIx (fun _ => Kernel.cellOf fn L) fun e => e.xor.map (Kernel.wordArg args))
        Kernel.FootBuf.width b.1 (vals b.1 b.2.2.nodes) x := by
  intro b hb x hxb
  obtain ⟨qb, hqb, rfl⟩ := Valuation.mem_blocksWith hb
  obtain ⟨rest, hrest⟩ := hqb
  exact Kernel.Foot.effAt_reach hF hL hn hP h hk hf hM n hp ⟨rest, hrest⟩
    (fun b' hb' => Kernel.footOf_phi_ret hF hp hr b'
      (List.IsPrefix.subset (⟨rest, by rw [← hrest]; rfl⟩ : (l, ds, S) :: qb <+: (l, ds, S) :: q)
        hb'))
    (fun qs y hq => WalkWith.dests hw qs y (hq.trans ⟨rest, hrest⟩)) hfn x hxb

-- `Kernel.Foot.effAt_path`'s 7059b5af form at a kernel without a literal stride
-- (`Kernel.fnStride fn = none`), where a thread's cell is its number (`Kernel.cellOf_none`), its
-- index `fun _ => id` read as the thread's one element (`j = t`). With a
-- literal stride the old form is false: MojoProofTest/FootFcrs.lean gives thread 128 the cell 256
-- at a stride of 256 and blocks of 128. At a footprint whose written buffers have no partner
-- (`hx0`), as `Kernel.Foot.effAt_reach`'s.
example {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid}
    {c : Nat → Ctx} (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : noAlloca paths = true) (hP : F.Pre fn P.layout args m)
    (h : Grid.start P fn L args m ch oracle = .ok (g, c)) {k : Nat} (hk : k < g.threads.size)
    {f : Frame} (hf : (Grid.thread g k).frames = [f]) {M : Mem}
    (hM : Kernel.Foot.Keeps F fn args g.mem (· = k) M) (n : Nat) {l : Nat} {ds : List Cond}
    {S : Summary} {q : List (Nat × List Cond × Summary)} (hp : (l, ds, S) :: q ∈ paths)
    (hw : WalkWith false (Valuation.entry (c k) n M f) ((l, ds, S) :: q))
    (hr : ((Valuation.entry (c k) n M f).lastWith false l S q).2.2.exit = .ret)
    (hfn : P.entry fn.name = some fn := by rfl)
    (hst : Kernel.fnStride fn = none) (hx0 : ∀ e ∈ F.bufs, e.writes = true → e.xor = none) :
    ∀ b ∈ (Valuation.entry (c k) n M f).blocksWith false l S q, ∀ x ∈ b.2.2.effs,
      Kernel.Foot.EffAt F fn args (fun _ t j => j = t) Kernel.FootBuf.width b.1
        (vals b.1 b.2.2.nodes) x := fun b hb x hx' => by
  have h' := Kernel.Foot.EffAt.unpair (fun e he hw => by simp [hx0 e he hw])
    (Kernel.Foot.effAt_path hF hL hn hP h hk hf hM n hp hw hr hfn b hb x hx')
  rwa [Kernel.cellOf_none L hst] at h'

/-- **A path's run keeps `Kernel.Foot.Accs` at the next thread**, for every footprint: under
`Kernel.Foot.effAt_path`'s premises, for widths `wd` that agree with `Kernel.FootBuf.width` on
`F`'s buffers, if `M`'s trace has `F`'s accesses at `k` (`Kernel.Foot.Accs`: each write, and
each read of a written buffer, at the elements `Kernel.pairIx` gives from the thread's cell
`Kernel.cellOf` and the buffer's partner, the cell, or the cell or the cell xor the partner when
the cell is below that; each other read in a block no written buffer names, at any offset), the
trace of every memory `me` the last block's effects give has them at `k + 1`
(`Kernel.Foot.Accs.path`: each effect of the walk is at its place, `Kernel.Foot.effAt_path`, and
thread `k` is below `k + 1`). A store may be at the partner; with an injective cell index each
written element is one thread's at most (`Kernel.Foot.Excl.of_pair`). -/
theorem Kernel.Foot.Accs.of_foot {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid}
    {c : Nat → Ctx} (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : noAlloca paths = true) (hP : F.Pre fn P.layout args m)
    (h : Grid.start P fn L args m ch oracle = .ok (g, c)) {k : Nat} (hk : k < g.threads.size)
    {f : Frame} (hf : (Grid.thread g k).frames = [f]) {M : Mem}
    (hM : Kernel.Foot.Keeps F fn args g.mem (· = k) M) (n : Nat) {l : Nat} {ds : List Cond}
    {S : Summary} {q : List (Nat × List Cond × Summary)} (hp : (l, ds, S) :: q ∈ paths)
    (hw : WalkWith false (Valuation.entry (c k) n M f) ((l, ds, S) :: q))
    (hr : ((Valuation.entry (c k) n M f).lastWith false l S q).2.2.exit = .ret)
    {wd : Kernel.FootBuf → Nat} (hwd : ∀ e ∈ F.bufs, Kernel.FootBuf.width e = wd e)
    (hT : Kernel.Foot.Accs F fn args
      (Kernel.pairIx (fun _ => Kernel.cellOf fn L) fun e => e.xor.map (Kernel.wordArg args)) wd k
      M.trace) {me : Mem}
    (hrun : SEff.run ((Valuation.entry (c k) n M f).lastWith false l S q).1
      (vals ((Valuation.entry (c k) n M f).lastWith false l S q).1
        ((Valuation.entry (c k) n M f).lastWith false l S q).2.2.nodes)
      ((Valuation.entry (c k) n M f).lastWith false l S q).2.2.effs = .ok me)
    (hfn : P.entry fn.name = some fn := by rfl) :
    Kernel.Foot.Accs F fn args
      (Kernel.pairIx (fun _ => Kernel.cellOf fn L) fun e => e.xor.map (Kernel.wordArg args)) wd
      (k + 1) me.trace := by
  obtain ⟨-, -, -, -, hwho, -⟩ := Kernel.start_entry h hk hf M n hfn
  exact Kernel.Foot.Accs.path (by rw [hwho]; exact Nat.lt_succ_self k)
    (fun b hb x hx => Kernel.Foot.EffAt.wd_congr hwd
      (Kernel.Foot.effAt_path hF hL hn hP h hk hf hM n hp hw hr hfn b hb x hx))
    (hT.mono (Nat.le_succ k)) hrun

-- `Kernel.Foot.Accs.of_foot`'s 7059b5af form at a kernel without a literal stride
-- (`Kernel.fnStride fn = none`), where a thread's cell is its number (`Kernel.cellOf_none`), its
-- index `fun _ => id` read as the thread's one element (`j = t`). With a
-- literal stride the old form is false: MojoProofTest/FootFcrs.lean gives thread 128 the cell 256
-- at a stride of 256 and blocks of 128. At a footprint whose written buffers have no partner
-- (`hx0`), as `Kernel.Foot.effAt_reach`'s.
example {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid}
    {c : Nat → Ctx} (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : noAlloca paths = true) (hP : F.Pre fn P.layout args m)
    (h : Grid.start P fn L args m ch oracle = .ok (g, c)) {k : Nat} (hk : k < g.threads.size)
    {f : Frame} (hf : (Grid.thread g k).frames = [f]) {M : Mem}
    (hM : Kernel.Foot.Keeps F fn args g.mem (· = k) M) (n : Nat) {l : Nat} {ds : List Cond}
    {S : Summary} {q : List (Nat × List Cond × Summary)} (hp : (l, ds, S) :: q ∈ paths)
    (hw : WalkWith false (Valuation.entry (c k) n M f) ((l, ds, S) :: q))
    (hr : ((Valuation.entry (c k) n M f).lastWith false l S q).2.2.exit = .ret)
    {wd : Kernel.FootBuf → Nat} (hwd : ∀ e ∈ F.bufs, Kernel.FootBuf.width e = wd e)
    (hT : Kernel.Foot.Accs F fn args (fun _ t j => j = t) wd k M.trace) {me : Mem}
    (hrun : SEff.run ((Valuation.entry (c k) n M f).lastWith false l S q).1
      (vals ((Valuation.entry (c k) n M f).lastWith false l S q).1
        ((Valuation.entry (c k) n M f).lastWith false l S q).2.2.nodes)
      ((Valuation.entry (c k) n M f).lastWith false l S q).2.2.effs = .ok me)
    (hfn : P.entry fn.name = some fn := by rfl)
    (hst : Kernel.fnStride fn = none) (hx0 : ∀ e ∈ F.bufs, e.writes = true → e.xor = none) :
    Kernel.Foot.Accs F fn args (fun _ t j => j = t) wd (k + 1) me.trace := by
  have hix : ∀ e ∈ F.bufs, e.writes = true → ∀ t j,
      (Kernel.pairIx (fun _ => Kernel.cellOf fn L) fun e => e.xor.map (Kernel.wordArg args)) e t j ↔
        j = t := fun e he hw t j =>
    (Kernel.pairIx_none (f := fun _ => Kernel.cellOf fn L)
      (x := fun e => e.xor.map (Kernel.wordArg args)) (e := e) (by simp [hx0 e he hw]) t j).trans
      (by simp only [Kernel.cellOf_none L hst, id])
  exact (Kernel.Foot.Accs.of_foot hF hL hn hP h hk hf hM n hp hw hr hwd
    (hT.congr fun e he hw t j => (hix e he hw t j).symm) hrun hfn).congr hix

end MojoProof.Sym
