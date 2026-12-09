import MojoProof.Kernels.FootHold

/-!
# The blocks of a footprint's accesses, and the maps' loads of its paths

For every footprint `Kernel.footOf` gives, the pointer of each effect of a block a path reaches
is into the block of a buffer of the footprint, at a multiple of the access's size, with no bound
on any index. Hence the path keeps each block no written buffer names, and the loads the maps read
give words below the maps' terms (`Kernel.MapLoads`, the premise of `Kernel.idxUb_holds_maps`), so
each effect is at its place (`Kernel.Foot.effAt_reach`):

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
* `Kernel.Foot.effAt_reach`, `Kernel.Foot.effAt_path`, `Kernel.Foot.Accs.of_foot`: every effect
  of a block a path reaches is at its place (`Kernel.Foot.EffAt`), an access at a bounded index
  through `Kernel.idxUb_holds_maps` with `Kernel.Foot.load_maps`.

The order breaks a cycle: the maps' loads are read through `Kernel.Foot.acc_block`, which asks no
bound, so the bounds (`Kernel.idxUbMaps`) may read the maps. For every footprint and every start
of a launch; an instance: `MojoProofTest.FootRun.vaddF_effAt21` (`Kernel.Foot.effAt_reach`). An
index a map bounds reads the map's load, and `Kernel.accOf` refuses an index that reads a load
(`Kernel.wordW`), so `Kernel.Foot.load_maps` has no instance at a map yet
(MojoProofTest/RepeatRead.lean, `riAccs` at the map).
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
    (hfn : P.entry fn.name = some fn := by rfl) :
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
    (hfn : P.entry fn.name = some fn := by rfl) : r.block = cb := by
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
    (hfn : P.entry fn.name = some fn := by rfl) :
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
  obtain ⟨accs, h1, h2, -, -⟩ := Kernel.footOf_some hF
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
    (hfn : P.entry fn.name = some fn := by rfl) :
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
    (hfn : P.entry fn.name = some fn := by rfl) :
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
    (hfn : P.entry fn.name = some fn := by rfl) :
    Kernel.MapLoads P fn fuel F.maps (Valuation.entry (c k) n M f) l ds S qb args :=
  Kernel.Foot.load_maps hF hn hP h hk hf hM n hp hqb hx hro fuel hfn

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
  have hap' : Kernel.pathAccs P fn (((l, ds, S) :: q).length + 1) F.maps [] [] ((l, ds, S) :: q) =
      some ap := hap
  have hone := fun {e : Kernel.FootBuf} (he : e ∈ F.bufs) => Kernel.footOf_one_written hF hL hp he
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
      Kernel.effAt P fn fuel F.maps (Sb :: ((ps₀.map (·.2.2)).reverse ++ []))
        (Kernel.guardsTo [] [] lb ps₀) x = some (some (e₀, s)) →
      (Kernel.accOf P fn fuel F.maps (Sb :: ((ps₀.map (·.2.2)).reverse ++ []))
        (Kernel.guardsTo [] [] lb ps₀) st inv t sp al p = some (e₀, s) ∨ s = none ∧
        Kernel.baseAcc P fn fuel (Sb :: ((ps₀.map (·.2.2)).reverse ++ [])) st inv t sp al p =
          some e₀ ∧
        Kernel.effBase P.layout fn fuel (Sb :: ((ps₀.map (·.2.2)).reverse ++ [])) e₀.param x =
          true) →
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
          hone heF hw (by rw [hcx]; rfl) (by rw [hcp]; exact Kernel.pathBase_at hxb hbx)] at hk'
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
      · obtain ⟨bx, rfl⟩ := Kernel.wordW_eval hF hL hkn (sc := Kernel.defArgs fn)
          (Kernel.Foot.Pre.defArgs_regs hP h hk hf hfn) hPr hfnV hE 64 (hxq hq₁)
          (fun h => absurd h Bool.false_ne_true) hwW hxi
        obtain ⟨hok, hcnt⟩ := Kernel.idxCnt_eval (B := B) (args := args)
          (lt_trans hc63 (by norm_num))
        have hH := Kernel.idxUb_holds_maps hx hPr hfnV (Kernel.Foot.Pre.int_regs hP h hk hf hfn)
          (Kernel.guardsTo_hg hd hsplit)
          (Kernel.Foot.load_maps hF hn hP h hk hf hM n hp hqb hx (Kernel.footOf_maps_ro hF) fuel
            hfn)
          64 hq₁ hB hok hxi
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
