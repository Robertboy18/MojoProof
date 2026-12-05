import MojoProof.Kernels.FootHold

/-!
# The pointer of each access of a footprint's path

For every footprint `Kernel.footOf` gives, each effect of a block a path reaches has its pointer,
with no premise on the value of any operand (docs/proofs/safe.md, "The theorem over a launch
family (plan)"):

* `Kernel.resolve_inl`: an operand that `Kernel.resolve` reads as a register of the path's start
  is a register; `Kernel.pathObls_ordered`: each block of a path whose obligations
  `Kernel.pathObls` accepts is ordered (`Kernel.ordered`).
* `Kernel.Foot.ElemAt`: an access's pointer is thread `k`'s element of a buffer of the footprint
  that reads or writes it, at the buffer's block and `k` times the access type's stored size,
  with `k` below the buffer's count; `Kernel.Foot.PtrAt`: each `load` and `store` of a block has
  its statement and such a pointer, a `load` of a `byval` copy a pointer to a block no buffer's
  argument names.
* `Kernel.Foot.acc_ptr`: under `Kernel.Foot.effAt_reach`'s premises, each effect of the last
  block of a path's prefix has its pointer (`Kernel.Foot.PtrAt`): the index's value is a word
  (`Kernel.indexKey_val`), the thread's number below the count of the guard the path takes
  (`Kernel.indexKey_gidx`, `Kernel.Foot.Pre.taken_lt`), the base the buffer's pointer at offset 0
  (`Kernel.Foot.Pre.base_val`), and the `getelementptr` the element's
  (`Kernel.Foot.Pre.gep_node`).
* `Kernel.Foot.ElemAt.load`, `Kernel.Foot.ElemAt.load_at`: the `load` node through such a
  pointer of a read buffer is a defined value, a word for a float type, at a memory whose read
  buffers' bytes over their extents are data (the second: whose read buffers' blocks are the
  caller's).
* `Kernel.Foot.run_ptr`: effects with their pointers run, at a memory with each written
  buffer's block of the caller's but for its bytes, when each store's value has an encoding at
  its type (`Kernel.Foot.Pre.store_at` at the stored size).

For every footprint and every start of a launch of its launch test. Instances:
`Kernels.vadd_acc21`, `Kernels.vadd_ptr21`, `Kernels.vadd_loads21` and `Kernels.vadd_run21`
(MojoProof/Kernels/VaddFoot.lean), at vector_addition's block 21. No module of the witness
check imports this one.
-/

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- **An operand that resolves to a register of the path's start is a register**: for every
fuel, context, operand `p` and register `r`, if `Kernel.resolve` gives `.inl r` at `p`, `p` is a
register (the one the chase starts from, not always `r`). -/
theorem Kernel.resolve_inl {fuel : Nat} {ctx : List Summary} {p : SVal} {r : Nat}
    (h : Kernel.resolve fuel ctx p = some (.inl r)) : ∃ r', p = .reg r' := by
  cases p <;> first
    | exact ⟨_, rfl⟩
    | (cases fuel <;> cases ctx <;> simp [Kernel.resolve] at h)

/-- **Each block of a path whose obligations `Kernel.pathObls` accepts is ordered**, for every
program, function, fuel, parameters `sc`, blocks `pre` before it and path `ps`: each block of
`ps` has its summary `Kernel.ordered` (the first test `Kernel.pathObls` makes of each block). -/
theorem Kernel.pathObls_ordered {P : Program} {fn : Func} {fuel : Nat} {sc : List Nat} :
    ∀ {pre : List Summary} {ps : List (Nat × List Cond × Summary)},
      Kernel.pathObls P fn fuel sc pre ps = true → ∀ b ∈ ps, Kernel.ordered b.2.2 = true
  | _, [], _, b, hb => absurd hb List.not_mem_nil
  | _, (_, _, S) :: _, h, b, hb => by
    simp only [Kernel.pathObls, Bool.and_eq_true] at h
    rcases List.mem_cons.1 hb with rfl | hb
    · exact h.1.1.1
    · exact Kernel.pathObls_ordered h.2 b hb

/-- **An access's pointer is thread `k`'s element of a buffer of the footprint**: for footprint
`F`, kernel `fn`, arguments `args`, layout `l`, thread `k`, valuation `V`, node values `vs`, a
store (`st`) or a load, type `t`, address space `sp`, alignment `al` and pointer operand `p`: a
buffer `e` of `F` that writes (a store) or reads (a load) has an argument naming block `cb`
(`Kernel.argBlock`), space `sp`, 0 or 1, alignment `al = some A`, with `A` dividing `t`'s
positive stored size (`Layout.stored`), `t` a data type (`Kernel.dataTy`), and extent a word
parameter `q`'s value times that size, with `k` below `q`'s argument (`Kernel.wordArg`); and `p`
is the pointer `k` times the size into `cb`. -/
def Kernel.Foot.ElemAt (F : Kernel.Foot) (fn : Func) (args : List Val) (l : Layout) (k : Nat)
    (V : Valuation) (vs : List (Except Fault Val)) (st : Bool) (t : Ty) (sp : Nat)
    (al : Option Nat) (p : SVal) : Prop :=
  ∃ e ∈ F.bufs, ∃ cb A q, (if st then e.writes else e.reads) = true ∧
    Kernel.argBlock fn args e.param = some cb ∧ e.space = sp ∧ (sp = 0 ∨ sp = 1) ∧
    al = some A ∧ e.align = A ∧ 0 < l.stored t ∧ A ∣ l.stored t ∧ Kernel.dataTy t = true ∧
    e.extent = .mul (.word q) (.const (l.stored t)) ∧ k < Kernel.wordArg args q ∧
    p.eval V vs = .ok (.ptr ⟨cb, ((k * l.stored t : Nat) : Int)⟩)

/-- **An effect has its pointer**, for footprint `F`, kernel `fn`, arguments `args`, layout `l`,
thread `k`, valuation `V` and node values `vs`: a `load` is of a `load` statement of some type
`t`, space `sp` and alignment `al`, through either a register holding the pointer at offset 0 to
a block no buffer's argument names (a `byval` copy) or thread `k`'s element of a read buffer
(`Kernel.Foot.ElemAt`); a `store` is of a `store` statement of some type, space and alignment,
through thread `k`'s element of a written buffer; an `alloca` or a lifetime marker has none. -/
def Kernel.Foot.PtrAt (F : Kernel.Foot) (fn : Func) (args : List Val) (l : Layout) (k : Nat)
    (V : Valuation) (vs : List (Except Fault Val)) : SEff → Prop
  | .load lbl pc p => ∃ (dst : Option Nat) (vol : Bool) (t : Ty) (sp : Nat) (pv : Value)
      (al : Option Nat) (md : List (String × Nat)),
      V.stmt lbl pc = some ⟨dst, .load vol t (.mk (.ptr sp) pv) al, md⟩ ∧
      ((∃ r b, p = .reg r ∧ p.eval V vs = .ok (.ptr ⟨b, 0⟩) ∧
          ∀ e ∈ F.bufs, Kernel.argBlock fn args e.param ≠ some b) ∨
        Kernel.Foot.ElemAt F fn args l k V vs false t sp al p)
  | .store lbl pc _ p => ∃ (dst : Option Nat) (vol : Bool) (t : Ty) (pv : Value) (sp : Nat)
      (pv' : Value) (al : Option Nat) (md : List (String × Nat)),
      V.stmt lbl pc = some ⟨dst, .store vol (.mk t pv) (.mk (.ptr sp) pv') al, md⟩ ∧
      Kernel.Foot.ElemAt F fn args l k V vs true t sp al p
  | .alloca .. | .live .. => False

/-- **Each access of a footprint's path has its pointer**, for every footprint: for every
program `P`, kernel `fn` that is its entry of its name (`hfn`, an auto-param), list of paths and
footprint `F` that `Kernel.footOf P fn paths` gives, launch `L` of `F`'s launch test, paths
without `alloca`'s (`noAlloca`), arguments `args` and memory `m` of `F.Pre`, start `(g, c)`,
thread `k` of `g` with frame `f`, memory `M` of `Kernel.Foot.Keeps` at `(· = k)`, step count `n`,
path `(l, ds, S) :: q` of the list and prefix `qb` of `q` whose blocks, with `(l, ds, S)`, exit
without `phi`s and whose exits go to the next block from thread `k`'s entry valuation on `M`
(`hd`; a walk's, `WalkWith.dests`, the last block's conditions not asked): each effect of the
last block of `(l, ds, S) :: qb` (`Valuation.lastWith`) has its pointer there
(`Kernel.Foot.PtrAt`, layout `P.layout`, thread `k`), unconditionally, with no premise on any
operand's value. A `load` of a `byval` copy is through the copy's register, a pointer to a block
thread `k` owns (`Grid.start_arg`) that no buffer's argument names
(`Kernel.Foot.Pre.start_bufs`). An access of a buffer (`Kernel.accOf`) is through a one-index
`getelementptr` node (`Kernel.nodeOf_val`; each block is ordered, `Kernel.pathObls_ordered`) whose
index is a word (`Kernel.indexKey_val`) with the global index's key, so the guard the path takes
bounds the thread's number by the count (`Kernel.indexKey_gidx`, `Kernel.guardsTo_mem`,
`Valuation.taken_at_dests`, `Kernel.Foot.Pre.taken_lt`) and the word is the thread's number
(below `Kernel.countBound`); its base is the buffer's pointer at offset 0
(`Kernel.Foot.Pre.base_val`), so the node is `k` elements into the buffer's block
(`Kernel.Foot.Pre.gep_node`; `F.Pre`'s `nowrap` keeps the offset below `2 ^ 63`), at a buffer of
`F` that covers the access (`Kernel.addBuf_fold`). The premises that carry the weight are `hF`
(the accesses and the guards), `hP`, `hM` and `hd` (the guard taken). -/
theorem Kernel.Foot.acc_ptr {P : Program} {fn : Func}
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
      Kernel.Foot.PtrAt F fn args P.layout k
        ((Valuation.entry (c k) n M f).lastWith false l S qb).1
        (vals ((Valuation.entry (c k) n M f).lastWith false l S qb).1
          ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.nodes) x := by
  have hal : ∀ {qs : List (Nat × List Cond × Summary)}, qs <+: q →
      ∀ x ∈ qs, SEff.allocates x.2.2.effs = false := fun hq x hx =>
    noAlloca_mem hn hp x (List.mem_cons_of_mem _ (hq.subset hx))
  have hS : SEff.allocates S.effs = false := noAlloca_mem hn hp _ List.mem_cons_self
  have ho : ∀ b ∈ (l, ds, S) :: qb, Kernel.ordered b.2.2 = true := fun b hb =>
    Kernel.pathObls_ordered (Kernel.footOf_obls hF hp).1 b (by
      rcases List.mem_cons.1 hb with h | h
      · exact h ▸ List.mem_cons_self
      · exact List.mem_cons_of_mem _ (hqb.subset h))
  obtain ⟨hkn, hPr, hfnV, hE, -, -⟩ := Kernel.start_entry h hk hf M n hfn
  have hrs : ∀ s ∈ F.scalars, ∀ r, Kernel.paramOf fn r = some s.param →
      ∃ v : BitVec s.width, args[s.param]? = some (.bits s.width v) ∧ v.toNat < s.bound ∧
        (Valuation.entry (c k) n M f).regs r = some (.bits s.width v) := by
    intro s hs r hr
    obtain ⟨v, hv, hvb⟩ := hP.scalars s hs
    obtain ⟨p, hpq, hpb⟩ := Kernel.footOf_scalar hF hs
    exact ⟨v, hv, hvb, Kernel.Foot.Pre.arg_regs hP h hk hf hpq hpb hv hr hfn⟩
  obtain ⟨accs, h1, h2, h3, -⟩ := Kernel.footOf_some hF
  obtain ⟨j₀, hj₀⟩ := List.mem_iff_getElem?.1 hp
  obtain ⟨ap, hap, hapj⟩ := Kernel.getElem?_of_mapM h1 hj₀
  have hapm : ap ∈ accs := List.mem_of_getElem? hapj
  have hap' : Kernel.pathAccs P fn (((l, ds, S) :: q).length + 1) [] [] ((l, ds, S) :: q) =
      some ap := hap
  generalize ((l, ds, S) :: q).length + 1 = fuel at hap'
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
  rw [hpath] at hap'
  rw [hSb] at hxb
  obtain ⟨jx, hjx⟩ := List.mem_iff_getElem?.1 hxb
  obtain ⟨o, hacc0⟩ := Kernel.pathAccs_effAcc hap' x hxb
  obtain ⟨-, hfnb, -⟩ := Valuation.lastWith_k false (Valuation.entry (c k) n M f) l S qb
  have hfnb' : ((Valuation.entry (c k) n M f).lastWith false l S qb).1.fn = fn := hfnb.trans hfnV
  -- the pointer of an access `footOf` reads
  have place : ∀ {e₀ : Kernel.FootBuf} {s : Kernel.FootScalar} {st inv : Bool} {t : Ty}
      {sp : Nat} {al : Option Nat} {p : SVal},
      Kernel.effAcc P fn fuel (Sb :: ((ps₀.map (·.2.2)).reverse ++ []))
        (Kernel.guardsTo [] [] lb ps₀) x = some (some (e₀, s)) →
      Kernel.accOf P fn fuel (Sb :: ((ps₀.map (·.2.2)).reverse ++ []))
        (Kernel.guardsTo [] [] lb ps₀) st inv t sp al p = some (e₀, s) →
      Kernel.Foot.ElemAt F fn args P.layout k
        ((Valuation.entry (c k) n M f).lastWith false l S qb).1
        (vals ((Valuation.entry (c k) n M f).lastWith false l S qb).1
          ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.nodes) st t sp al p := by
    intro e₀ s st inv t sp al p hacc ha
    have hmem : (e₀, s) ∈ accs.flatten :=
      List.mem_flatten.2 ⟨ap, hapm, (Kernel.pathAccs_guard hap' rfl hjx hacc).1⟩
    have hsF : s ∈ F.scalars := by
      rw [h3, List.mem_eraseDups, List.mem_map]
      exact ⟨_, hmem, rfl⟩
    obtain ⟨e, heF, hce⟩ := hcov _ hmem
    obtain ⟨hcp, hcx, hca, hcs, hcw, -, hcr⟩ := hce
    obtain ⟨a, ctx₁, glbl, gpc, base, idx, res, fl, src, pv, ix, md, kk, tw, hal', hsp, h64, hnd,
      hst, hpos, hsz, hmod, hbp, hik, hfs, hext, hesp, hea, hwr, hbd, -, hdt, hrd⟩ :=
      Kernel.accOf_some ha
    rw [hctx] at hnd
    obtain ⟨qs₁, j₁, hq₁, hc₁, -, hv₁⟩ :=
      Kernel.nodeOf_val (V := Valuation.entry (c k) n M f) hx ho hnd
    subst hc₁
    obtain ⟨hx₁, ho₁⟩ := Kernel.prefix_blocks hx ho hq₁
    have hq₁q : qs₁ <+: q := hq₁.trans hqb
    obtain ⟨hk₁, hfn₁, -⟩ := Valuation.lastWith_k false (Valuation.entry (c k) n M f) l S qs₁
    -- the index is a word, the thread's number below the guard's count
    obtain ⟨bw, hib, hbeq⟩ := Kernel.indexKey_val (V := Valuation.entry (c k) n M f) hF hL hkn
      hx₁ ho₁ hik hPr hfnV hE
    obtain ⟨ps₂, yg, hp₂, hyg, hky⟩ := Kernel.indexKey_gidx hx₁ hik hib
    obtain ⟨gd, hgd, hgc⟩ := List.exists_of_findSome?_eq_some hfs
    rcases Kernel.guardsTo_mem (ds := dsb) (S := Sb) gd hgd with hgd |
      ⟨ps₁, yy, zz, ps₃, c₀, hs₁, hty, rfl⟩
    · cases hgd
    obtain ⟨qs, hqs, hyy, hcq, hdest⟩ := Valuation.taken_at_dests hd (hsplit.trans hs₁)
    rw [List.append_nil, ← hcq] at hgc
    have hlt := Kernel.Foot.Pre.taken_lt (q := s.param) (w := s.width) (b := s.bound) hF hL hP
      hkn hx hqs (hp₂.trans hq₁) hPr hfnV hE hyg hky hgc (by rw [hyy]; exact hty) hdest hsF
      hrs
    obtain ⟨v, hv, hvb⟩ := hP.scalars s hsF
    have hwa : Kernel.wordArg args s.param = v.toNat := by simp only [Kernel.wordArg, hv]
    have hlt' : k < v.toNat := hwa ▸ hlt
    rw [hbd] at hvb
    have htw : ∀ t, tw = some t → k < 2 ^ (t - 1) := fun t ht =>
      lt_of_lt_of_le hlt' ((Kernel.countBound_lt hvb).2 t ht)
    have hxi : idx.eval ((Valuation.entry (c k) n M f).lastWith false l S qs₁).1
        (vals ((Valuation.entry (c k) n M f).lastWith false l S qs₁).1
          ((Valuation.entry (c k) n M f).lastWith false l S qs₁).2.2.nodes) =
        .ok (.bits 64 (BitVec.ofNat 64 k)) := by rw [hib, hbeq htw]
    -- the buffer's block, its extent below `2 ^ 63`, its base and its shape
    obtain ⟨cb, hcb, ⟨xblk, hxblk, -⟩, -⟩ := hP.bufs e heF
    obtain ⟨cb', hcb', hnw, -⟩ := hP.nowrap e heF
    rw [hcb, Option.some.injEq] at hcb'
    subst hcb'
    have hw64 : (P.layout.ptr e.space).1 = 64 := by rw [hcs, hesp]; exact h64
    have hpos' : 0 < P.layout.size src := hsz ▸ hpos
    have hex : e.extent = .mul (.word s.param) (.const (P.layout.size src)) := by
      rw [hcx, hext, hsz]
    rw [hex, hw64] at hnw
    simp only [Kernel.Extent.eval] at hnw
    have h63 : k < 2 ^ 63 :=
      lt_trans (lt_of_lt_of_le hlt (Nat.le_mul_of_pos_right _ hpos')) hnw
    have hcb₀ : Kernel.argBlock fn args e₀.param = some cb := by rw [← hcp]; exact hcb
    have hbase := Kernel.Foot.Pre.base_val hP h hk hf (hM.1 k rfl) n hx₁ ho₁ hbp hcb₀ hfn
    obtain ⟨bs, hMb, -⟩ := hM.2 e heF cb hcb xblk (Grid.start_blocks h hxblk)
    have hsh : m.SameShape (· = cb) (Valuation.entry (c k) n M f).mem := by
      rintro b rfl
      rw [Kernel.Foot.Pre.start_shape hP heF hcb h b rfl, Grid.start_blocks h hxblk]
      show _ = (M.blocks b).map Block.shape
      rw [hMb]
      rfl
    have hsh₁ := Kernel.lastWith_sameShape hsh false l S qs₁ hS (hal hq₁q)
    have hg := Kernel.Foot.Pre.gep_node hP heF hex hpos' (by rw [hcs, hesp]; exact hsp)
      (le_of_eq hw64.symm) hlt h63 (hfn₁.trans hfnV) (by rw [hk₁]; exact hPr)
      (by rw [hcs, hesp]; exact hst) hxi hcb hbase hsh₁
    have hpv := hv₁ _ hg
    rw [hsz] at hpv
    refine ⟨e, heF, cb, a, s.param, ?_, hcb, hcs.trans hesp, hsp, hal', hca.trans hea, hpos,
      Nat.dvd_of_mod_eq_zero hmod, hdt, hcx.trans hext, hlt, hpv⟩
    cases st
    · exact hcr hrd
    · exact hcw hwr
  rcases o with _ | ⟨e₀, s⟩
  · -- a load of a `byval` copy
    obtain ⟨lbl, pc, p, r, i, qq, d, t, sp, o', al, md, rfl, hres, hq, hpq, hs, hl⟩ :=
      Kernel.effAcc_none hacc0
    refine ⟨d, false, t, sp, o', al, md, Valuation.stmt_of_fn hfnb' hs, .inl ?_⟩
    rw [hctx] at hres
    have hrl := Kernel.resolve_lastWith (V := Valuation.entry (c k) n M f) (l := l) (ds := ds)
      (S := S) fuel hx p
    simp only [hres] at hrl
    obtain ⟨hpn, hu⟩ := Kernel.paramOf_some hq hpq
    obtain ⟨v, hv⟩ : ∃ v, args[i]? = some v := by
      have hi : i < args.length := hP.arity ▸ (List.getElem?_eq_some_iff.1 hpq).1
      exact ⟨_, List.getElem?_eq_getElem hi⟩
    obtain ⟨w, hreg, hA⟩ := Grid.start_arg h hk hf hpq hv hpn hu hfn
    obtain ⟨bb, bs, rfl, -, -, -, hblk⟩ := hA.1 t (Kernel.copyLoad_whole hl).1
    have ey : (p.eval ((Valuation.entry (c k) n M f).lastWith false l S qb).1
        (vals ((Valuation.entry (c k) n M f).lastWith false l S qb).1
          ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.nodes)).toOption =
        some (.ptr ⟨bb, 0⟩) := by
      rw [← hreg]
      exact hrl
    obtain ⟨r', rfl⟩ := Kernel.resolve_inl hres
    refine ⟨r', bb, rfl, Except.eq_ok_of_toOption ey, fun e he hcb => ?_⟩
    have hb := (Kernel.Foot.Pre.start_bufs hP h e he bb hcb _ hblk).1
    simp [byvalBlock] at hb
  · rcases Kernel.effAcc_acc hacc0 with ⟨lbl, pc, p, d, t, sp, o', al, md, rfl, hs, ha⟩ |
      ⟨lbl, pc, v, p, d, t, tv, sp, o', al, md, rfl, hs, ha⟩
    · exact ⟨d, false, t, sp, o', al, md, Valuation.stmt_of_fn hfnb' hs, .inr (place hacc0 ha)⟩
    · exact ⟨d, false, t, tv, sp, o', al, md, Valuation.stmt_of_fn hfnb' hs, place hacc0 ha⟩

/-- **The load of thread `k`'s element of a read buffer is defined**, for every footprint: for
every footprint `F`, kernel `fn`, program `P`, arguments `args` and memory `m` of `F.Pre` (layout
`P.layout`), thread `k`, valuation `V` of program `P` (`hPr`), node values `vs`, statement `pc`
of block `lbl` that loads a `t` through a pointer of space `sp` with alignment `al`, and operand
`p` that is thread `k`'s element of a read buffer (`Kernel.Foot.ElemAt`), if `V`'s memory has
each read buffer's block of `m` but for its bytes and those bytes over the buffer's extent are
data (`hM`, `Mem.DataBytes`): the node `SNode.load lbl pc p` is a defined value `v`
(`Val.defined`), for a float type `t = .fp ft` a word of `ft`'s width. `Kernel.Foot.Pre.load_data`
at the element size `l.stored t`, `SNode.eval_load` (the alignment `some A` with `A` dividing the
positive stored size is `A` itself), `Kernel.load_fp_bits`. `hM` is the premise that carries the
weight: on a buffer both read and written it asks the stores before the load to keep its bytes
data. -/
theorem Kernel.Foot.ElemAt.load {F : Kernel.Foot} {fn : Func} {P : Program} {args : List Val}
    {m : Mem} (hP : F.Pre fn P.layout args m) {k : Nat} {V : Valuation}
    {vs : List (Except Fault Val)} {t : Ty} {sp : Nat} {al : Option Nat} {p : SVal}
    (hE : Kernel.Foot.ElemAt F fn args P.layout k V vs false t sp al p) (hPr : V.ctx.prog = P)
    {lbl pc : Nat} {dst : Option Nat} {vol : Bool} {pv : Value} {md : List (String × Nat)}
    (hs : V.stmt lbl pc = some ⟨dst, .load vol t (.mk (.ptr sp) pv) al, md⟩)
    (hM : ∀ e ∈ F.bufs, e.reads = true → ∀ c, Kernel.argBlock fn args e.param = some c →
      (∀ x, m.blocks c = some x → ∃ bs, V.mem.blocks c = some { x with bytes := bs }) ∧
        V.mem.DataBytes c (e.extent.eval args)) :
    ∃ v, (SNode.load lbl pc p).eval V vs = .ok v ∧ v.defined = true ∧
      ∀ ft, t = .fp ft → ∃ b, v = .bits ft.fmt.bitWidth b := by
  subst hPr
  obtain ⟨e, he, cb, A, q, hr, hcb, rfl, hsp, rfl, hA, hpos, hAs, ht, hx, hk, hp⟩ := hE
  change e.reads = true at hr
  obtain ⟨hMs, hD⟩ := hM e he hr cb hcb
  rw [hx] at hD
  simp only [Kernel.Extent.eval] at hD
  obtain ⟨v, hl, hd⟩ := Kernel.Foot.Pre.load_data hP he hx ht le_rfl hpos hsp
    ⟨1, by rw [hA, Nat.mul_one]⟩ hAs hk hcb hMs hD V.ctx.who
  have hal : V.ctx.prog.layout.alignOf (some A) t = A := by
    cases A with
    | zero => exact absurd (Nat.eq_zero_of_zero_dvd hAs) (Nat.pos_iff_ne_zero.1 hpos)
    | succ A => rfl
  refine ⟨v, SNode.eval_load hs hp (by rw [hal]; exact hl) (by simp [hd]), hd, ?_⟩
  rintro ft rfl
  exact Kernel.load_fp_bits hl hd

/-- **The load of thread `k`'s element of a read buffer is defined, on the caller's blocks**:
`Kernel.Foot.ElemAt.load` at a valuation `V` whose memory has each read buffer's block of `m`
itself (`hM`, as after loads only, `Valuation.after_loads_blocks`), whose bytes over the
extent are data by `F.Pre`'s field `data`. For every footprint, with `Kernel.Foot.ElemAt.load`'s
other premises; not for a buffer both read and written after a store into it. -/
theorem Kernel.Foot.ElemAt.load_at {F : Kernel.Foot} {fn : Func} {P : Program} {args : List Val}
    {m : Mem} (hP : F.Pre fn P.layout args m) {k : Nat} {V : Valuation}
    {vs : List (Except Fault Val)} {t : Ty} {sp : Nat} {al : Option Nat} {p : SVal}
    (hE : Kernel.Foot.ElemAt F fn args P.layout k V vs false t sp al p) (hPr : V.ctx.prog = P)
    {lbl pc : Nat} {dst : Option Nat} {vol : Bool} {pv : Value} {md : List (String × Nat)}
    (hs : V.stmt lbl pc = some ⟨dst, .load vol t (.mk (.ptr sp) pv) al, md⟩)
    (hM : ∀ e ∈ F.bufs, e.reads = true → ∀ c, Kernel.argBlock fn args e.param = some c →
      V.mem.blocks c = m.blocks c) :
    ∃ v, (SNode.load lbl pc p).eval V vs = .ok v ∧ v.defined = true ∧
      ∀ ft, t = .fp ft → ∃ b, v = .bits ft.fmt.bitWidth b :=
  hE.load hP hPr hs fun e he hr c hc => by
    obtain ⟨c', hc', blk, hb, hdat⟩ := hP.data e he hr
    rw [hc, Option.some.injEq] at hc'
    subst hc'
    exact ⟨fun x hx => ⟨x.bytes, by rw [hM e he hr _ hc, hx]⟩,
      ⟨blk, by rw [hM e he hr _ hc]; exact hb, hdat⟩⟩

/-- **The effects of a block run through their pointers**, for every footprint: for every
footprint `F`, kernel `fn`, program `P`, arguments `args` and memory `m` of `F.Pre` (layout
`P.layout`), thread `k`, valuation `V` of program `P` (`hPr`), node values `vs`, list `es` of
effects each with its pointer (`hE`, `Kernel.Foot.PtrAt`, which `Kernel.Foot.acc_ptr` gives at
the last block of a path's prefix), whose stores' value operands have values the layout encodes
at the store's type (`hv`), and memory `M` with each written buffer's block of `m` but for its
bytes (`hM`; `Kernel.Foot.Keeps` with `Grid.start_blocks` gives it at the start's memory): the
effects run from `M` (`SEff.apply`) to some memory. A `load` effect only logs its access
(`SEff.apply_load`); a `store` is `Kernel.Foot.Pre.store_at` at its buffer's element, at the
stored size of its type (`Kernel.Foot.ElemAt`), and keeps every written buffer's block but for
its bytes (`Mem.store_blocks_self`, `Mem.store_blocks`). An `alloca` or a lifetime marker has no
`Kernel.Foot.PtrAt`. The premises that carry the weight are `hE`, `hv` (a store's value; a word
or float `Kernel.wordW_val` or `Kernel.floatV_val` gives has an encoding) and `hM`. -/
theorem Kernel.Foot.run_ptr {F : Kernel.Foot} {fn : Func} {P : Program} {args : List Val}
    {m : Mem} (hP : F.Pre fn P.layout args m) {k : Nat} {V : Valuation}
    {vs : List (Except Fault Val)} (hPr : V.ctx.prog = P) {es : List SEff}
    (hE : ∀ x ∈ es, Kernel.Foot.PtrAt F fn args P.layout k V vs x)
    (hv : ∀ lbl pc v p, SEff.store lbl pc v p ∈ es → ∃ x, v.eval V vs = .ok x ∧
      ∀ dst vol t pv sp pv' al md,
        V.stmt lbl pc = some ⟨dst, .store vol (.mk t pv) (.mk (.ptr sp) pv') al, md⟩ →
        (P.layout.encode t x).isSome = true)
    {M : Mem} (hM : ∀ e ∈ F.bufs, e.writes = true → ∀ c,
      Kernel.argBlock fn args e.param = some c →
      ∀ x, m.blocks c = some x → ∃ bs, M.blocks c = some { x with bytes := bs }) :
    ∃ M', es.foldlM (SEff.apply V vs) M = .ok M' := by
  subst hPr
  revert hE hv
  revert M
  induction es with
  | nil => exact fun {M} _ _ _ => ⟨M, rfl⟩
  | cons x es ih =>
    intro M hM hE hv
    have ih' := fun {M₁ : Mem} hM₁ => ih (M := M₁) hM₁
      (fun y hy => hE y (List.mem_cons_of_mem _ hy))
      (fun lbl pc v p hy => hv lbl pc v p (List.mem_cons_of_mem _ hy))
    have hx := hE x List.mem_cons_self
    cases x with
    | load lbl pc p =>
      obtain ⟨dst, vol, t, sp, pv, al, md, hs, hp⟩ := hx
      obtain ⟨q, hq⟩ : ∃ q, p.eval V vs = .ok (.ptr q) := by
        rcases hp with ⟨r, b, -, hp, -⟩ | ⟨e, -, cb, -, -, -, -, -, -, -, -, -, -, -, -, -, hp⟩
        · exact ⟨_, hp⟩
        · exact ⟨_, hp⟩
      obtain ⟨M₁, h₁, hb⟩ : ∃ M₁, (SEff.load lbl pc p).apply V vs M = .ok M₁ ∧
          M₁.blocks = M.blocks := ⟨_, SEff.apply_load hs hq, rfl⟩
      exact SEff.foldlM_cons_ex h₁
        (ih' (M₁ := M₁) fun e he hw c hc y hy => by rw [hb]; exact hM e he hw c hc y hy)
    | store lbl pc v p =>
      obtain ⟨dst, vol, t, pv, sp, pv', al, md, hs, e, he, cb, A, q, hw, hcb, rfl, hsp, rfl,
        hA, hpos, hAs, -, hx, hk, hp⟩ := hx
      change e.writes = true at hw
      obtain ⟨x, hxv, henc⟩ := hv lbl pc v p List.mem_cons_self
      have hal : V.ctx.prog.layout.alignOf (some A) t = A := by
        cases A with
        | zero => exact absurd (Nat.eq_zero_of_zero_dvd hAs) (Nat.pos_iff_ne_zero.1 hpos)
        | succ A => rfl
      obtain ⟨M₁, h₁⟩ := Kernel.Foot.Pre.store_at hP he hw hx le_rfl hpos hsp
        ⟨1, by rw [hA, Nat.mul_one]⟩ hAs hk hcb (hM e he hw cb hcb) V.ctx.who
        (henc _ _ _ _ _ _ _ _ hs)
      have happ : (SEff.store lbl pc v p).apply V vs M = .ok M₁ := by
        simp only [SEff.apply, hs, hxv, hp]
        rw [hal]
        exact h₁
      refine SEff.foldlM_cons_ex happ (ih' (M₁ := M₁) fun e' he' hw' c hc y hy => ?_)
      obtain ⟨bs, hb⟩ := hM e' he' hw' c hc y hy
      by_cases hcc : cb = c
      · subst hcc
        obtain ⟨B, bs', hB, hB'⟩ := Mem.store_blocks_self h₁
        change M.blocks cb = some B at hB
        rw [hb, Option.some.injEq] at hB
        subst hB
        exact ⟨_, hB'⟩
      · exact ⟨bs, (Mem.store_blocks h₁ hcc).trans hb⟩
    | alloca => exact (hx : False).elim
    | live => exact (hx : False).elim

end MojoProof.Sym
