import MojoProof.Kernels.FootHold

/-!
# The blocks of a footprint's accesses, and the maps' loads of its paths

For every footprint `Kernel.footOf` gives, the pointer of each effect of a block a path reaches
is into the block of a buffer of the footprint, at a multiple of the access's size, with no bound
on any index. Hence the path keeps each block no written buffer names, and the loads the maps read
give words below the maps' terms (`Kernel.MapLoads`, the premise of `Kernel.idxUb_holds_maps`), the
bounds by which each effect is at its place (`Kernel.Foot.effAt_reach`,
MojoProof/Kernels/FootReach.lean):

* `Kernel.gep_off`: a one-index `getelementptr` keeps its base's block and moves its offset by a
  multiple of the element's size, modulo the pointer width.
* `Kernel.Foot.InBuf`, `Kernel.Foot.BlockAt`: an effect's pointer is into the block of a buffer
  read for a load and written for a store, at a multiple of the access's size modulo `2 ^ 64`.
* `Kernel.Foot.node_gep`, `Kernel.Foot.gepBuf_block`: a `getelementptr` node on a buffer's base,
  at a path's last block from thread `k`'s entry valuation, points into the buffer's block.
* `Kernel.pathObls_ordered`: each block of a path whose obligations `Kernel.pathObls` accepts is
  ordered (`Kernel.ordered`).
* `Kernel.Foot.acc_block`: each effect of the last block of a path's prefix has
  `Kernel.Foot.BlockAt`, from the structure of `Kernel.accOf`'s and `Kernel.baseAcc`'s accesses
  alone, not their bounds.
* `Kernel.Foot.run_keeps`, `Kernel.Foot.walk_keeps`: such effects, and so the blocks of a path
  before a block, keep each block but for its bytes and each block no written buffer names as it
  is; `Kernel.Foot.Keeps.read_block`: a buffer only read keeps the caller's block.
* `Kernel.Foot.load_maps`: when each map of the footprint is a buffer it reads and does not write
  (`Kernel.footOf_maps_ro`), the maps' loads of the path hold (`Kernel.MapLoads`).

The order breaks a cycle: the maps' loads are read through `Kernel.Foot.acc_block`, which asks no
bound, so the bounds (`Kernel.idxUbMaps`) may read the maps. For every footprint and every start
of a launch. A map bounds an index through a guard whose bound reads the map's load
(`Kernel.idxGuard`, `Kernel.mapBnd`): `MojoProofTest.FootMap.mg_load_maps` is
`Kernel.Foot.load_maps` at the map `[(0, .word 2)]` of a footprint `Kernel.footOf` gives, at a
start.
-/

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- **A one-index `getelementptr` keeps its base's block and moves its offset by a multiple of
the element's size, modulo the pointer width**, for every layout `l`, memory `m`, flags `fl`,
source type `src`, space `a`, index `iv` and pointers `p` and `r`: when `gep` gives `r` from `p`,
`r` is in `p`'s block and, for some integer `z`, `r`'s offset is `p`'s plus `z` times `src`'s size
modulo `2 ^ w`, `w` the space's pointer width (the offset wraps, `Int.bmod`, so the multiple holds
modulo `2 ^ w` only). -/
theorem Kernel.gep_off {l : Layout} {m : Mem} {fl : GepFlags} {src : Ty} {a : Nat} {iv : Val}
    {p r : Ptr} (h : gep l m fl src a [iv] (.ptr p) = .ok (.ptr r)) :
    r.block = p.block ∧ ∃ z : Int,
      r.off % 2 ^ (l.ptr a).1 = (p.off + z * l.size src) % 2 ^ (l.ptr a).1 := by
  have hW : ((2 : Int) ^ (l.ptr a).1) = ((2 ^ (l.ptr a).1 : Nat) : Int) := by push_cast; rfl
  cases iv with
  | bits w b =>
    simp only [gep, gepPtr] at h
    simp [gepSteps, gepSteps.into, bind, Except.bind, pure, Except.pure] at h
    repeat' split at h
    all_goals try (cases h; done)
    all_goals
      injection h with h
      injection h with h
      subst h
      refine ⟨rfl, ?_⟩
      first
        | (refine ⟨b.toInt, ?_⟩; rw [hW]; exact Int.bmod_emod)
        | (refine ⟨b.toInt.bmod (2 ^ (l.ptr a).1), ?_⟩; rw [hW]; exact Int.bmod_emod)
        | (refine ⟨0, ?_⟩; simp)
  | _ => simp [gep, gepPtr, bind, pure, Except.pure] at h

/-- **An access's pointer is into a buffer's block at a multiple of the access's size**, for
footprint `F`, kernel `fn`, arguments `args`, layout `l`, valuation `V`, node values `vs`, a store
(`st`) or a load, type `t` and operand `p`: a buffer of `F`, written for a store and read for a
load, has its argument's block `cb` (`Kernel.argBlock`), and each pointer `p` evaluates to is in
`cb` at an offset that is, modulo `2 ^ 64`, an integer times `t`'s stored size. -/
def Kernel.Foot.InBuf (F : Kernel.Foot) (fn : Func) (args : List Val) (l : Layout) (V : Valuation)
    (vs : List (Except Fault Val)) (st : Bool) (t : Ty) (p : SVal) : Prop :=
  ∃ e ∈ F.bufs, ∃ cb, (if st then e.writes else e.reads) = true ∧
    Kernel.argBlock fn args e.param = some cb ∧ ∀ r, p.eval V vs = .ok (.ptr r) →
      r.block = cb ∧ ∃ z : Int, r.off % 2 ^ 64 = z * l.stored t % 2 ^ 64

/-- **An effect's pointer is into a footprint buffer's block**, for footprint `F`, kernel `fn`,
arguments `args`, layout `l`, valuation `V` and node values `vs`: a `load` has its statement, of
a struct type (a load of a `byval` copy) or with `Kernel.Foot.InBuf` at a load of its type; a
`store` has its statement and `Kernel.Foot.InBuf` at a store of its type; an `alloca` or a
lifetime marker has none. Weaker than `Kernel.Foot.PtrAt` (`Kernel.Foot.PtrAt.blockAt`): no
element below a count, so `Kernel.Foot.acc_block` gives it without the bounds. -/
def Kernel.Foot.BlockAt (F : Kernel.Foot) (fn : Func) (args : List Val) (l : Layout)
    (V : Valuation) (vs : List (Except Fault Val)) : SEff → Prop
  | .load lbl pc p => ∃ (dst : Option Nat) (vol : Bool) (t : Ty) (sp : Nat) (pv : Value)
      (al : Option Nat) (md : List (String × Nat)),
      V.stmt lbl pc = some ⟨dst, .load vol t (.mk (.ptr sp) pv) al, md⟩ ∧
      ((∃ fs, t = .struct fs) ∨ Kernel.Foot.InBuf F fn args l V vs false t p)
  | .store lbl pc _ p => ∃ (dst : Option Nat) (vol : Bool) (t : Ty) (pv : Value) (sp : Nat)
      (pv' : Value) (al : Option Nat) (md : List (String × Nat)),
      V.stmt lbl pc = some ⟨dst, .store vol (.mk t pv) (.mk (.ptr sp) pv') al, md⟩ ∧
      Kernel.Foot.InBuf F fn args l V vs true t p
  | .alloca .. | .live .. => False

/-- **A `getelementptr` node on a buffer's base points into the buffer's block, at a multiple of
its element's size**, for every footprint `F`: under the premises of `Kernel.Foot.Pre.base_val`
(as `Kernel.Foot.gepBuf_block`'s), at operand `p` of the path's last block that `Kernel.nodeOf`
reads as the `getelementptr` node of statement `pc` of block `lbl` on `base`, which
`Kernel.bufParam` reads as parameter `i`'s pointer, whose argument names `cb`, each pointer `r`
that `p` evaluates to at the last block (walked from thread `k`'s entry valuation on `M`) is into
`cb`, and, when that statement is a one-index `getelementptr` of source type `src` in space `a`,
at an offset that is, modulo the space's pointer width, an integer times `src`'s size: `p` is the
node (`Kernel.resolve_lastWith`) at the last block of a prefix, whose base is the pointer to `cb`
at offset 0 there (`Kernel.Foot.Pre.base_val`), and `Kernel.gep_off`. -/
theorem Kernel.Foot.node_gep {P : Program} {fn : Func} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid}
    {c : Nat → Ctx} (hP : F.Pre fn P.layout args m)
    (h : Grid.start P fn L args m ch oracle = .ok (g, c)) {k : Nat} (hk : k < g.threads.size)
    {f : Frame} (hf : (Grid.thread g k).frames = [f]) {M : Mem}
    (hM : ∀ b x, g.mem.blocks b = some x → x.owner = .thread k → M.blocks b = some x) (n : Nat)
    {fuel l : Nat} {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (ho : ∀ b ∈ (l, ds, S) :: ps, Kernel.ordered b.2.2 = true) {p : SVal} {ctx : List Summary}
    {lbl pc : Nat} {base idx : SVal} {i cb : Nat}
    (hn : Kernel.nodeOf fuel (((l, ds, S) :: ps).map (·.2.2)).reverse p =
      some (ctx, .gep lbl pc base idx))
    (hb : Kernel.bufParam P.layout fn fuel ctx base = some i)
    (hc : Kernel.argBlock fn args i = some cb) (h0 : cb ≠ 0)
    (hS : SEff.allocates S.effs = false) (hps : ∀ x ∈ ps, SEff.allocates x.2.2.effs = false)
    (hsp : (M.blocks cb).map Block.space = some 1) {r : Ptr}
    (hr : p.eval ((Valuation.entry (c k) n M f).lastWith false l S ps).1
      (vals ((Valuation.entry (c k) n M f).lastWith false l S ps).1
        ((Valuation.entry (c k) n M f).lastWith false l S ps).2.2.nodes) = .ok (.ptr r))
    (hfn : P.entry fn.name = some fn := by mojo_entry) :
    r.block = cb ∧ ∀ dst fl src a pv ix md,
      fn.stmtAt lbl pc = some ⟨dst, .gep fl src (.mk (.ptr a) pv) [ix], md⟩ →
      ∃ z : Int,
        r.off % 2 ^ (P.layout.ptr a).1 = z * P.layout.size src % 2 ^ (P.layout.ptr a).1 := by
  unfold Kernel.nodeOf at hn
  split at hn
  next S' pre' j hres =>
    have hr' := Kernel.resolve_lastWith (V := Valuation.entry (c k) n M f) (l := l) (ds := ds)
      (S := S) fuel hx p
    simp only [hres] at hr'
    obtain ⟨qs, hq, hctx, he⟩ := hr'
    obtain ⟨pre, hpre⟩ := Valuation.lastWith_ctx false (Valuation.entry (c k) n M f) l ds S qs
    simp only [Option.map_eq_some_iff] at hn
    obtain ⟨a, ha, he2⟩ := hn
    simp only [Prod.mk.injEq] at he2
    obtain ⟨rfl, rfl⟩ := he2
    rw [hpre] at hctx
    obtain ⟨rfl, rfl⟩ := List.cons.inj hctx
    rw [← hpre] at hb
    have hS' := Kernel.ordered_last false (Valuation.entry (c k) n M f) (ds := ds) fun b hb =>
      ho b (((List.prefix_cons_inj _).2 hq).subset hb)
    rw [hr] at he
    simp only [SVal.eval, Kernel.vals_ordered hS' ha, Option.getD_some] at he
    have key : ∀ z : Except Fault Val, (Except.ok (Val.ptr r) : Except Fault Val).toOption =
        z.toOption → z = .ok (.ptr r) := by
      intro z hz
      cases z with
      | error e => cases hz
      | ok v => cases hz; rfl
    have hgv := key _ he
    obtain ⟨hx', ho'⟩ := Kernel.prefix_blocks hx ho hq
    have hbase := Kernel.Foot.Pre.base_val hP h hk hf hM n hx' ho' hb hc h0 hS
      (fun x hx => hps x (hq.subset hx)) hsp hfn
    obtain ⟨hk₁, hfn₁, -⟩ := Valuation.lastWith_k false (Valuation.entry (c k) n M f) l S qs
    obtain ⟨-, hPr, hfnV, -⟩ := Kernel.start_entry h hk hf M n hfn
    simp only [SNode.eval] at hgv
    split at hgv
    · rename_i hst
      rw [hbase] at hgv
      obtain ⟨iv, -, hgv⟩ := Except.bind_eq_ok.1 hgv
      obtain ⟨bv, hbv, hgv⟩ := Except.bind_eq_ok.1 hgv
      cases hbv
      rw [hk₁, hPr] at hgv
      obtain ⟨hrb, z, hz⟩ := Kernel.gep_off hgv
      refine ⟨hrb, fun dst fl src a pv ix md hs => ?_⟩
      rw [Valuation.stmt_of_fn (hfn₁.trans hfnV) hs] at hst
      cases hst
      exact ⟨z, by simpa using hz⟩
    · cases hgv
  next => cases hn

/-- **A `getelementptr` on a buffer's base points into the buffer's block**, for every footprint
`F`: under the premises of `Kernel.Foot.Pre.base_val` (`F.Pre`, a start, thread `k` of it with
frame `f`, a memory `M` with the start's blocks thread `k` owns, a step count `n`, a path whose
blocks exit without `phi`s and are ordered, without `alloca`'s, and a block `cb` other than 0 of
space 1 in `M`), at operand `p` of the path's last block that `Kernel.gepBuf` reads as a
`getelementptr` on parameter `i`'s pointer, whose argument names `cb` (`Kernel.argBlock`), each
pointer `p` evaluates to at the last block (walked from thread `k`'s entry valuation on `M`) is
into `cb` (`Kernel.Foot.node_gep`). -/
theorem Kernel.Foot.gepBuf_block {P : Program} {fn : Func} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid}
    {c : Nat → Ctx} (hP : F.Pre fn P.layout args m)
    (h : Grid.start P fn L args m ch oracle = .ok (g, c)) {k : Nat} (hk : k < g.threads.size)
    {f : Frame} (hf : (Grid.thread g k).frames = [f]) {M : Mem}
    (hM : ∀ b x, g.mem.blocks b = some x → x.owner = .thread k → M.blocks b = some x) (n : Nat)
    {fuel l : Nat} {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (ho : ∀ b ∈ (l, ds, S) :: ps, Kernel.ordered b.2.2 = true) {p : SVal} {i cb : Nat}
    (hg : Kernel.gepBuf P.layout fn fuel (((l, ds, S) :: ps).map (·.2.2)).reverse p = some i)
    (hc : Kernel.argBlock fn args i = some cb) (h0 : cb ≠ 0)
    (hS : SEff.allocates S.effs = false) (hps : ∀ x ∈ ps, SEff.allocates x.2.2.effs = false)
    (hsp : (M.blocks cb).map Block.space = some 1) {r : Ptr}
    (hr : p.eval ((Valuation.entry (c k) n M f).lastWith false l S ps).1
      (vals ((Valuation.entry (c k) n M f).lastWith false l S ps).1
        ((Valuation.entry (c k) n M f).lastWith false l S ps).2.2.nodes) = .ok (.ptr r))
    (hfn : P.entry fn.name = some fn := by mojo_entry) : r.block = cb := by
  obtain ⟨ctx, lbl, pc, base, idx, hn, hb⟩ : ∃ ctx lbl pc base idx,
      Kernel.nodeOf fuel (((l, ds, S) :: ps).map (·.2.2)).reverse p =
        some (ctx, .gep lbl pc base idx) ∧ Kernel.bufParam P.layout fn fuel ctx base = some i := by
    unfold Kernel.gepBuf at hg
    split at hg
    · rename_i hn
      exact ⟨_, _, _, _, _, hn, hg⟩
    · cases hg
  exact (Kernel.Foot.node_gep hP h hk hf hM n hx ho hn hb hc h0 hS hps hsp hr hfn).1

/-- **Each block of a path whose obligations `Kernel.pathObls` accepts is ordered**, for every
program, function, fuel, parameters `sc` and `bs`, blocks `pre` before it and path `ps`: each
block of `ps` has its summary `Kernel.ordered` (the first test `Kernel.pathObls` makes of each
block). -/
theorem Kernel.pathObls_ordered {P : Program} {fn : Func} {fuel : Nat} {sc bs : List Nat} :
    ∀ {pre : List Summary} {ps : List (Nat × List Cond × Summary)},
      Kernel.pathObls P fn fuel sc bs pre ps = true → ∀ b ∈ ps, Kernel.ordered b.2.2 = true
  | _, [], _, b, hb => absurd hb List.not_mem_nil
  | _, (_, _, S) :: _, h, b, hb => by
    simp only [Kernel.pathObls, Bool.and_eq_true] at h
    rcases List.mem_cons.1 hb with rfl | hb
    · exact h.1.1.1
    · exact Kernel.pathObls_ordered h.2 b hb

/-- **Each effect of a block a path reaches is through a footprint buffer's block, at a multiple
of its size**, for every footprint, with no bound on any index: for a footprint `F` of the paths
(`Kernel.footOf`), paths without `alloca`'s, arguments `args` and memory `m` of `F.Pre`, a start,
thread `k` of it with frame `f`, a memory `M` of `Kernel.Foot.Keeps` at `(· = k)`, a step count
`n`, a path `(l, ds, S) :: q` of the list and a prefix `qb` of `q` whose blocks exit without
`phi`s (`Kernel.Foot.effAt_reach`'s premises but the launch test and the exits' destinations),
each effect of the last block of `(l, ds, S) :: qb` from thread `k`'s entry valuation on `M` has
`Kernel.Foot.BlockAt`: a load of a `byval` copy is of a struct (`Kernel.copyLoad_struct`); every
other load or store is an access `Kernel.pathAccs` reads (`Kernel.pathAccs_effAcc`), of a buffer
of `F` (`Kernel.addBuf_fold`) read for a load and written for a store, through the buffer's base
at offset 0 (`Kernel.baseAcc_some`, `Kernel.Foot.Pre.base_val`) or a one-index `getelementptr` on
it whose element has the access's stored size (`Kernel.accOf_some`, `Kernel.Foot.node_gep`). It
reads the accesses' structure, not their bounds, so `Kernel.Foot.load_maps` reads the maps' loads
through it, and the bounds (`Kernel.idxUbMaps`) may read the maps. -/
theorem Kernel.Foot.acc_block {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid}
    {c : Nat → Ctx} (hF : Kernel.footOf P fn paths = some F)
    (hn : noAlloca paths = true) (hP : F.Pre fn P.layout args m)
    (h : Grid.start P fn L args m ch oracle = .ok (g, c)) {k : Nat} (hk : k < g.threads.size)
    {f : Frame} (hf : (Grid.thread g k).frames = [f]) {M : Mem}
    (hM : Kernel.Foot.Keeps F fn args g.mem (· = k) M) (n : Nat) {l : Nat} {ds : List Cond}
    {S : Summary} {q : List (Nat × List Cond × Summary)} (hp : (l, ds, S) :: q ∈ paths)
    {qb : List (Nat × List Cond × Summary)} (hqb : qb <+: q)
    (hx : ∀ b ∈ (l, ds, S) :: qb, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (hfn : P.entry fn.name = some fn := by mojo_entry) :
    ∀ x ∈ ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.effs,
      Kernel.Foot.BlockAt F fn args P.layout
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
  obtain ⟨-, -, hfnV, -, -, -⟩ := Kernel.start_entry h hk hf M n hfn
  obtain ⟨accs, h1, h2, -, -⟩ := Kernel.footOf_parts hF
  obtain ⟨j₀, hj₀⟩ := List.mem_iff_getElem?.1 hp
  obtain ⟨ap, hap, hapj⟩ := Kernel.getElem?_of_mapM h1 hj₀
  have hapm : ap ∈ accs := List.mem_of_getElem? hapj
  have hap' : Kernel.pathAccs P fn (((l, ds, S) :: q).length + 1) F.maps [] [] ((l, ds, S) :: q) =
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
  -- the block of an access `footOf` reads
  have place : ∀ {e₀ : Kernel.FootBuf} {s : Option Kernel.FootScalar} {st inv : Bool} {t : Ty}
      {sp : Nat} {al : Option Nat} {p : SVal},
      Kernel.effAt P fn fuel F.maps (Sb :: ((ps₀.map (·.2.2)).reverse ++ []))
        (Kernel.guardsTo [] [] lb ps₀) x = some (some (e₀, s)) →
      (Kernel.accOf P fn fuel F.maps (Sb :: ((ps₀.map (·.2.2)).reverse ++ []))
        (Kernel.guardsTo [] [] lb ps₀) st inv t sp al p = some (e₀, s) ∨ s = none ∧
        Kernel.baseAcc P fn fuel (Sb :: ((ps₀.map (·.2.2)).reverse ++ [])) st inv t sp al p =
          some e₀ ∧
        Kernel.effBase P.layout fn fuel (Sb :: ((ps₀.map (·.2.2)).reverse ++ [])) e₀.param x =
          true) →
      Kernel.Foot.InBuf F fn args P.layout
        ((Valuation.entry (c k) n M f).lastWith false l S qb).1
        (vals ((Valuation.entry (c k) n M f).lastWith false l S qb).1
          ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.nodes) st t p := by
    intro e₀ s st inv t sp al p hacc ha
    have hmem : (e₀, s) ∈ accs.flatten :=
      List.mem_flatten.2 ⟨ap, hapm, Kernel.pathAccs_at hap' rfl hjx hacc⟩
    obtain ⟨e, heF, hce⟩ := hcov _ hmem
    obtain ⟨hcp, -, -, -, hcw, -, hcr, -⟩ := hce
    obtain ⟨cb, hcb, -, -⟩ := hP.bufs e heF
    have hcb₀ : Kernel.argBlock fn args e₀.param = some cb := by rw [← hcp]; exact hcb
    rcases ha with ha | ⟨rfl, hb, -⟩
    swap
    · -- an access at the buffer's base: the pointer at offset 0
      obtain ⟨a₀, i₀, -, -, -, -, -, -, hbp, rfl⟩ := Kernel.baseAcc_some hb
      rw [hctx] at hbp
      have hbase := Kernel.Foot.Pre.base_val hP h hk hf (hM.1 k rfl) n hx ho hbp hcb₀
        (Kernel.Foot.Pre.block_ne hP heF hcb) hS (hal hqb)
        (Kernel.Foot.Keeps.space hP h hM heF hcb) hfn
      refine ⟨e, heF, cb, ?_, hcb, fun r hr => ?_⟩
      · cases st
        · exact hcr rfl
        · exact hcw rfl
      · rw [hbase] at hr
        cases hr
        exact ⟨rfl, 0, by simp⟩
    obtain ⟨a₀, ctx₁, glbl, gpc, base, idx, res, fl, src, pv, ix, md, cnt, -, -, h64,
      hnd, hst, -, hsz, -, hbp, hro, -, -, -, -, -⟩ := Kernel.accOf_some ha
    have hrw0 : (if st then e₀.writes else e₀.reads) = true := by
      rcases hro with ⟨-, -, -, -, hwr, hrd, -⟩ | ⟨-, -, -, -, -, rfl, -, hrd⟩ |
        ⟨-, -, -, -, -, hwr, hrd, -⟩ | ⟨-, -, -, -, -, -, -, -, hwr, hrd, -⟩
      · cases st <;> simp [hwr, hrd]
      · simpa using hrd
      · cases st <;> simp [hwr, hrd]
      · cases st <;> simp [hwr, hrd]
    rw [hctx] at hnd
    refine ⟨e, heF, cb, ?_, hcb, fun r hr => ?_⟩
    · cases st
      · exact hcr hrw0
      · exact hcw hrw0
    obtain ⟨hrb, hoff⟩ := Kernel.Foot.node_gep hP h hk hf (hM.1 k rfl) n hx ho hnd hbp hcb₀
      (Kernel.Foot.Pre.block_ne hP heF hcb) hS (hal hqb) (Kernel.Foot.Keeps.space hP h hM heF hcb)
      hr hfn
    obtain ⟨z, hz⟩ := hoff _ _ _ _ _ _ _ hst
    rw [h64, hsz] at hz
    exact ⟨hrb, z, hz⟩
  rcases o with _ | ⟨e₀, s⟩
  · -- a load of a `byval` copy: of a struct
    obtain ⟨lbl, pc, p, r, i, qq, d, t, sp, o', al, md, rfl, -, -, -, hs, hl⟩ :=
      Kernel.effAcc_none (Kernel.effAt_none hacc0)
    exact ⟨d, false, t, sp, o', al, md, Valuation.stmt_of_fn hfnb' hs, .inl
      (Kernel.copyLoad_struct hl)⟩
  · rcases Kernel.effAt_acc hacc0 with ⟨lbl, pc, p, d, t, sp, o', al, md, rfl, hs, ha⟩ |
      ⟨lbl, pc, v, p, d, t, tv, sp, o', al, md, rfl, hs, ha⟩
    · exact ⟨d, false, t, sp, o', al, md, Valuation.stmt_of_fn hfnb' hs, .inr (place hacc0 ha)⟩
    · exact ⟨d, false, t, tv, sp, o', al, md, Valuation.stmt_of_fn hfnb' hs, place hacc0 ha⟩

/-- **Effects through their buffers' blocks keep the blocks no written buffer names**, for every
footprint `F`, kernel `fn`, arguments `args`, layout `l`, valuation `V`, node values `vs` and list
`es` of effects each with `Kernel.Foot.BlockAt`: if `es` run from `M` to `M'` (`SEff.apply` in
turn), `M'` has each block of `M` but for its bytes, and each block that no buffer `F` writes
names (`Kernel.argBlock`) as it is: a `load` only logs (`SEff.apply_load_blocks`), a `store` puts
bytes into its block (`Mem.store_blocks_self`) and keeps the others (`Mem.store_blocks`), its
block a written buffer's. -/
theorem Kernel.Foot.run_keeps {F : Kernel.Foot} {fn : Func} {args : List Val} {l : Layout}
    {V : Valuation} {vs : List (Except Fault Val)} :
    ∀ {es : List SEff}, (∀ x ∈ es, Kernel.Foot.BlockAt F fn args l V vs x) →
      ∀ {M M' : Mem}, es.foldlM (SEff.apply V vs) M = .ok M' →
      (∀ b x, M.blocks b = some x → ∃ bs, M'.blocks b = some { x with bytes := bs }) ∧
      ∀ b, (∀ e ∈ F.bufs, e.writes = true → Kernel.argBlock fn args e.param ≠ some b) →
        M'.blocks b = M.blocks b
  | [], _, _, _, h => by
    cases h
    exact ⟨fun _ x hx => ⟨x.bytes, hx⟩, fun _ _ => rfl⟩
  | x :: es, hE, M, M', h => by
    rw [List.foldlM_cons] at h
    obtain ⟨M₁, h₁, h₂⟩ := Except.bind_eq_ok.1 h
    obtain ⟨ih₁, ih₂⟩ := Kernel.Foot.run_keeps (fun y hy => hE y (List.mem_cons_of_mem _ hy)) h₂
    have hstep : (∀ b y, M.blocks b = some y → ∃ bs, M₁.blocks b = some { y with bytes := bs }) ∧
        ∀ b, (∀ e ∈ F.bufs, e.writes = true → Kernel.argBlock fn args e.param ≠ some b) →
          M₁.blocks b = M.blocks b := by
      have hx := hE x List.mem_cons_self
      cases x with
      | load lbl pc p =>
        have hb := SEff.apply_load_blocks h₁
        exact ⟨fun b y hy => ⟨y.bytes, by rw [hb]; exact hy⟩, fun b _ => by rw [hb]⟩
      | store lbl pc v p =>
        obtain ⟨_, _, _, _, _, _, _, _, hs, e, he, cb, hw, hcb, hpe⟩ := hx
        change e.writes = true at hw
        simp only [SEff.apply, hs] at h₁
        obtain ⟨_, _, h₁⟩ := Except.bind_eq_ok.1 h₁
        obtain ⟨pv, hpv, h₁⟩ := Except.bind_eq_ok.1 h₁
        obtain ⟨q, hq, h₁⟩ := Except.bind_eq_ok.1 h₁
        obtain rfl : pv = .ptr q := by
          cases pv <;> first | (cases hq; rfl) | cases hq
        obtain ⟨hqb, -⟩ := hpe q hpv
        obtain ⟨qb', qo⟩ := q
        change qb' = cb at hqb
        subst qb'
        obtain ⟨B, bs, hB, hB'⟩ := Mem.store_blocks_self h₁
        refine ⟨fun b y hy => ?_, fun b hb => Mem.store_blocks h₁ fun hcb' => hb e he hw (by
          rw [hcb]; exact congrArg some hcb')⟩
        by_cases hq : cb = b
        · subst hq
          change M.blocks cb = some B at hB
          rw [hy, Option.some.injEq] at hB
          subst hB
          exact ⟨_, hB'⟩
        · exact ⟨y.bytes, (Mem.store_blocks h₁ hq).trans hy⟩
      | alloca => exact (hx : False).elim
      | live => exact (hx : False).elim
    refine ⟨fun b y hy => ?_, fun b hb => (ih₂ b hb).trans (hstep.2 b hb)⟩
    obtain ⟨bs, hbs⟩ := hstep.1 b y hy
    obtain ⟨bs', hbs'⟩ := ih₁ b _ hbs
    exact ⟨bs', hbs'⟩

/-- **A thread's memory along a path keeps the blocks no written buffer names**, for every
footprint: under `Kernel.Foot.acc_block`'s premises, the entry memory of the last block of
`(l, ds, S) :: qb` (`Valuation.lastWith`) has each block of `M` but for its bytes, and each block
that no buffer `F` writes names (`Kernel.argBlock`) as it is: each block before it ran its effects
through their buffers' blocks (`Kernel.Foot.acc_block`, `Kernel.Foot.run_keeps`) or faulted and
kept the memory (`Valuation.after`). -/
theorem Kernel.Foot.walk_keeps {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid}
    {c : Nat → Ctx} (hF : Kernel.footOf P fn paths = some F)
    (hn : noAlloca paths = true) (hP : F.Pre fn P.layout args m)
    (h : Grid.start P fn L args m ch oracle = .ok (g, c)) {k : Nat} (hk : k < g.threads.size)
    {f : Frame} (hf : (Grid.thread g k).frames = [f]) {M : Mem}
    (hM : Kernel.Foot.Keeps F fn args g.mem (· = k) M) (n : Nat) {l : Nat} {ds : List Cond}
    {S : Summary} {q : List (Nat × List Cond × Summary)} (hp : (l, ds, S) :: q ∈ paths)
    {qb : List (Nat × List Cond × Summary)} (hqb : qb <+: q)
    (hx : ∀ b ∈ (l, ds, S) :: qb, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (hfn : P.entry fn.name = some fn := by mojo_entry) :
    (∀ b x, M.blocks b = some x → ∃ bs,
        ((Valuation.entry (c k) n M f).lastWith false l S qb).1.mem.blocks b =
          some { x with bytes := bs }) ∧
      ∀ b, (∀ e ∈ F.bufs, e.writes = true → Kernel.argBlock fn args e.param ≠ some b) →
        ((Valuation.entry (c k) n M f).lastWith false l S qb).1.mem.blocks b = M.blocks b := by
  induction qb using List.reverseRecOn with
  | nil => exact ⟨fun _ x hx => ⟨x.bytes, hx⟩, fun _ _ => rfl⟩
  | append_singleton qs y ih =>
    have hqs : qs <+: q := (List.prefix_append qs [y]).trans hqb
    have hx' : ∀ b ∈ (l, ds, S) :: qs, ∀ x d e, b.2.2.exit ≠ .phi x d e := fun b hb =>
      hx b (by
        rcases List.mem_cons.1 hb with hb | hb
        · exact hb ▸ List.mem_cons_self
        · exact List.mem_cons_of_mem _ (List.mem_append_left _ hb))
    obtain ⟨ih₁, ih₂⟩ := ih hqs hx'
    have hE := Kernel.Foot.acc_block hF hn hP h hk hf hM n hp hqs hx' hfn
    obtain ⟨ly, dy, Sy⟩ := y
    have e : ((Valuation.entry (c k) n M f).lastWith false l S (qs ++ [(ly, dy, Sy)])).1.mem =
        (((Valuation.entry (c k) n M f).lastWith false l S qs).1.after
          ((Valuation.entry (c k) n M f).lastWith false l S qs).2.2).mem := by
      rw [Valuation.lastWith_append]
      exact Valuation.intoWith_mem false _ _ _
    rw [e]
    cases hr : SEff.run ((Valuation.entry (c k) n M f).lastWith false l S qs).1
        (vals ((Valuation.entry (c k) n M f).lastWith false l S qs).1
          ((Valuation.entry (c k) n M f).lastWith false l S qs).2.2.nodes)
        ((Valuation.entry (c k) n M f).lastWith false l S qs).2.2.effs with
    | error =>
      show (∀ b x, M.blocks b = some x → ∃ bs, ((SEff.run _ _ _).toOption.getD _).blocks b =
        some { x with bytes := bs }) ∧ ∀ b, _ → ((SEff.run _ _ _).toOption.getD _).blocks b = _
      rw [hr]
      exact ⟨ih₁, ih₂⟩
    | ok me =>
      rw [Valuation.after_mem hr]
      obtain ⟨hr₁, hr₂⟩ := Kernel.Foot.run_keeps hE hr
      refine ⟨fun b x hx => ?_, fun b hb => (hr₂ b hb).trans (ih₂ b hb)⟩
      obtain ⟨bs, hbs⟩ := ih₁ b x hx
      obtain ⟨bs', hbs'⟩ := hr₁ b _ hbs
      exact ⟨bs', hbs'⟩

/-- **A buffer only read keeps the caller's block**, for every footprint: for every footprint
`F`, kernel `fn`, program `P`, launch `L`, arguments `args` and memory `m` of `F.Pre`, start
`(g, c)`, set `T` of threads and memory `M` of `Kernel.Foot.Keeps` of the start's memory at `T`,
the block of each buffer `e` that `F` reads and does not write is `m`'s in `M`, bytes and all:
`F.Pre`'s field `data` puts it in `m`, `Grid.start_blocks` in the start's memory, and
`Kernel.Foot.Keeps` keeps its bytes since `F` does not write `e`. -/
theorem Kernel.Foot.Keeps.read_block {F : Kernel.Foot} {fn : Func} {P : Program} {L : Launch}
    {args : List Val} {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid}
    {c : Nat → Ctx} (hP : F.Pre fn P.layout args m)
    (h : Grid.start P fn L args m ch oracle = .ok (g, c)) {T : Nat → Prop} {M : Mem}
    (hM : Kernel.Foot.Keeps F fn args g.mem T M) {e : Kernel.FootBuf} (he : e ∈ F.bufs)
    (hr : e.reads = true) (hw : e.writes = false) {cb : Nat}
    (hcb : Kernel.argBlock fn args e.param = some cb) : M.blocks cb = m.blocks cb := by
  obtain ⟨c', hc', blk, hb, -⟩ := hP.data e he hr
  rw [hcb, Option.some.injEq] at hc'
  subst hc'
  obtain ⟨bs, hbs, hkeep, -⟩ := hM.2 e he _ hcb blk (Grid.start_blocks h hb)
  rw [hkeep hw] at hbs
  rw [hbs, hb]

/-- **The maps' loads of a footprint's path hold**, for every footprint whose maps are buffers it
reads and does not write: under `Kernel.Foot.acc_block`'s premises and `hro` (each map `(i, T)` of
`F` is the parameter of a buffer of `F` that `F` reads and does not write: what
`Kernel.footOf_maps_ro` gives), at every fuel, each `i32` load node of the last block of a prefix
of `qb` whose effect the block runs and whose pointer `Kernel.gepBuf` reads as a `getelementptr`
on parameter `i`'s pointer evaluates, when it gives a word, to a 32-bit word below `T`'s value
(`Kernel.MapLoads`). The load is through a buffer's block at a multiple of 4 bytes
(`Kernel.Foot.acc_block`), `i`'s block (`Kernel.Foot.gepBuf_block`); the path's memory has that
block as `M` has it (`Kernel.Foot.walk_keeps`: no buffer `F` writes names it, by `F.Pre`'s field
`apart`), and `M` as `m` (`Kernel.Foot.Keeps.read_block`); the load decodes the block's 4 bytes at
a multiple of 4 (`Mem.load_inv`, `Mem.check_inv`), a word of 32 bits (`Layout.scalarOf_scalar`)
that `F.Pre`'s field `maps` bounds by `T`. -/
theorem Kernel.Foot.load_maps {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid}
    {c : Nat → Ctx} (hF : Kernel.footOf P fn paths = some F)
    (hn : noAlloca paths = true) (hP : F.Pre fn P.layout args m)
    (h : Grid.start P fn L args m ch oracle = .ok (g, c)) {k : Nat} (hk : k < g.threads.size)
    {f : Frame} (hf : (Grid.thread g k).frames = [f]) {M : Mem}
    (hM : Kernel.Foot.Keeps F fn args g.mem (· = k) M) (n : Nat) {l : Nat} {ds : List Cond}
    {S : Summary} {q : List (Nat × List Cond × Summary)} (hp : (l, ds, S) :: q ∈ paths)
    {qb : List (Nat × List Cond × Summary)} (hqb : qb <+: q)
    (hx : ∀ b ∈ (l, ds, S) :: qb, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (hro : ∀ i T, (i, T) ∈ F.maps →
      ∃ e ∈ F.bufs, e.param = i ∧ e.reads = true ∧ e.writes = false) (fuel : Nat)
    (hfn : P.entry fn.name = some fn := by mojo_entry) :
    Kernel.MapLoads P fn fuel F.maps (Valuation.entry (c k) n M f) l ds S qb args := by
  intro qs hqs i T hiT j lbl pc p hj he hg hw w' b hev
  have ho : ∀ b ∈ (l, ds, S) :: qb, Kernel.ordered b.2.2 = true := fun b hb =>
    Kernel.pathObls_ordered (Kernel.footOf_obls hF hp).1 b (by
      rcases List.mem_cons.1 hb with hb | hb
      · exact hb ▸ List.mem_cons_self
      · exact List.mem_cons_of_mem _ (hqb.subset hb))
  obtain ⟨hx', ho'⟩ := Kernel.prefix_blocks hx ho hqs
  have hS := Kernel.ordered_last false (Valuation.entry (c k) n M f) ho'
  have hqs' : qs <+: q := hqs.trans hqb
  -- the node's value on the whole table
  have e := (vals_getElem? ((Valuation.entry (c k) n M f).lastWith false l S qs).1
    ((Valuation.entry (c k) n M f).lastWith false l S qs).2.2.nodes j).symm.trans
    (Kernel.vals_ordered (V := ((Valuation.entry (c k) n M f).lastWith false l S qs).1) hS hj)
  rw [hj] at e
  have hev' := (Option.some.inj e).symm.trans hev
  -- the statement: an `i32` load
  obtain ⟨d₀, v₀, o₀, a₀, m₀, hst⟩ : ∃ d₀ v₀ o₀ a₀ m₀,
      fn.stmtAt lbl pc = some ⟨d₀, .load v₀ (.int 32) o₀ a₀, m₀⟩ := by
    unfold Kernel.intLoadW at hw
    split at hw
    · rename_i hst
      cases hw
      exact ⟨_, _, _, _, _, hst⟩
    · cases hw
  obtain ⟨hctx, hfnb, -⟩ := Valuation.lastWith_k false (Valuation.entry (c k) n M f) l S qs
  obtain ⟨-, hPr, hfn', -⟩ := Kernel.start_entry h hk hf M n hfn
  have hs' := Valuation.stmt_of_fn (hfnb.trans hfn') hst
  -- the map's buffer and its block
  obtain ⟨eq, heq, hpq, hrq, hwq⟩ := hro i T hiT
  obtain ⟨c₀, b₀, hc₀, hb₀, hbnd⟩ := hP.maps i T hiT
  have hc₀' : Kernel.argBlock fn args eq.param = some c₀ := by rw [hpq]; exact hc₀
  have hS₀ : SEff.allocates S.effs = false := noAlloca_mem hn hp _ List.mem_cons_self
  have hps₀ : ∀ x ∈ qs, SEff.allocates x.2.2.effs = false := fun x hx =>
    noAlloca_mem hn hp x (List.mem_cons_of_mem _ (hqs'.subset hx))
  -- the load's pointer: at a multiple of 4 bytes
  obtain ⟨dst, vol, t, sp, pv, al, md, hs, ⟨fs, rfl⟩ | ⟨e', -, cb, -, -, hpe⟩⟩ :=
    Kernel.Foot.acc_block hF hn hP h hk hf hM n hp hqs' hx' hfn _ he
  · rw [hs'] at hs
    cases hs
  rw [hs'] at hs
  cases hs
  simp only [SNode.eval, hs'] at hev'
  obtain ⟨pv₁, hpv₁, hev'⟩ := Except.bind_eq_ok.1 hev'
  obtain ⟨q₁, hq₁, hev'⟩ := Except.bind_eq_ok.1 hev'
  have hpq : pv₁ = .ptr q₁ := by
    cases pv₁ <;> first | (cases hq₁; rfl) | cases hq₁
  rw [hpq] at hpv₁
  obtain ⟨-, z, hz⟩ := hpe q₁ hpv₁
  have hcq : q₁.block = c₀ := Kernel.Foot.gepBuf_block hP h hk hf
    (fun b x hb ho => hM.1 k rfl b x hb ho) n hx' ho' hg hc₀ (Kernel.Foot.Pre.block_ne hP heq hc₀')
    hS₀ hps₀ (hM.space hP h heq hc₀') hpv₁ hfn
  -- the path keeps the map's block, as `M` has it from `m`
  have hkeep := (Kernel.Foot.walk_keeps hF hn hP h hk hf hM n hp hqs' hx' hfn).2 c₀
    fun e₁ he₁ hw₁ hc₁ => by
      have := List.inj_on_of_nodup_map hP.apart he₁ heq (hc₁.trans hc₀'.symm)
      rw [this, hwq] at hw₁
      cases hw₁
  have hread := Kernel.Foot.Keeps.read_block hP h hM heq hrq hwq hc₀'
  -- the load decodes the map's four bytes
  obtain ⟨v₁, hl₁, hev'⟩ := Except.bind_eq_ok.1 hev'
  have key : ∀ (cc : Bool) (x : Fault) (v w : Val),
      (bif cc then throw x else pure v : Except Fault Val) = .ok w → v = w := by
    intro cc x v w hc
    cases cc <;> cases hc
    rfl
  cases key _ _ _ _ hev'
  rw [hctx, hPr] at hl₁
  obtain ⟨blk, hck, hdec⟩ := Mem.load_inv hl₁
  obtain ⟨hblk, -, -, ⟨h0o, hsz⟩, -⟩ := Mem.check_inv hck
  rw [hcq] at hblk
  have hbb : blk = b₀ := Option.some.inj (hblk.symm.trans (hkeep.trans (hread.trans hb₀)))
  subst hbb
  have h4 : P.layout.stored (.int 32) = 4 := by
    simp [Layout.stored, Layout.storeSize, Layout.scalarBits]
  rw [h4] at hdec hsz hz
  obtain ⟨o, ho⟩ := Int.eq_ofNat_of_zero_le h0o
  have h4m : (o : Int) % 4 = 0 := by
    have := congrArg (· % (4 : Int)) hz
    simp only [Int.emod_emod_of_dvd _ (show (4 : Int) ∣ 2 ^ 64 by norm_num)] at this
    rw [← ho, this]
    simp
  rw [ho] at hdec hsz
  simp only [Int.toNat_natCast] at hdec
  have hdec' : P.layout.decode (.int 32) (blk.read (4 * (o / 4)) 4) = some (.bits w' b) := by
    rw [show 4 * (o / 4) = o by omega]
    exact hdec
  rcases Layout.scalarOf_scalar (show Layout.scalarOf 32 _ = _ from hdec') with
    ⟨a, ha⟩ | ha | ha
  · cases ha
    exact ⟨rfl, hbnd (o / 4) (by omega) _ _ hdec'⟩
  · cases ha
  · cases ha

-- `Kernel.Foot.load_maps`'s 72abf8f7 form, with the launch test `hL` and the exits'
-- destinations `hd` among its premises (the load's pointer was read through
-- `Kernel.Foot.acc_ptr`, which asks both).
set_option linter.unusedVariables false in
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
    (hro : ∀ i T, (i, T) ∈ F.maps →
      ∃ e ∈ F.bufs, e.param = i ∧ e.reads = true ∧ e.writes = false) (fuel : Nat)
    (hfn : P.entry fn.name = some fn := by mojo_entry) :
    Kernel.MapLoads P fn fuel F.maps (Valuation.entry (c k) n M f) l ds S qb args :=
  Kernel.Foot.load_maps hF hn hP h hk hf hM n hp hqb hx hro fuel hfn

end MojoProof.Sym
