import MojoProof.Kernels.FootPtr

/-!
# The place of each effect of a footprint's path

For every footprint `Kernel.footOf` gives, each effect of a block a path reaches is at its place
(`Kernel.Foot.EffAt`), at every start of a launch (docs/proofs/safe.md, "The theorem over a launch
family (plan)"):

* `Kernel.Foot.effAt_reach`, `Kernel.Foot.effAt_path`, `Kernel.Foot.Accs.of_foot`: every effect
  of a block a path reaches is at its place, an access at a bounded index through
  `Kernel.idxUb_holds_maps` with `Kernel.Foot.load_maps` (MojoProof/Kernels/FootMaps.lean).

`Kernel.accOf` reads a bounded index with the held integer loads (`Kernel.wordWith` with `ld`;
MojoProofTest/RepeatRead.lean, `riAccs` at the map), so the index's word asks that they are words
(`Kernel.IntLoads`): `Kernel.Foot.load_ints` (MojoProof/Kernels/FootPtr.lean) gives it at the data
the blocks before keep (`Kernel.Foot.walk_keepsData`), and this module follows FootPtr's. An
instance: `MojoProofTest.FootRun.vaddF_effAt21` (`Kernel.Foot.effAt_reach`).
-/

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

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
read-only buffer, at a 64-bit word read with the held integer loads (`Kernel.wordW_evalBelow`;
they are words, `Kernel.Foot.load_ints`, the blocks before keeping data,
`Kernel.Foot.walk_keepsData`) below the guard's count (`Kernel.idxCnt_eval`); so at that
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
    (hfn : P.entry fn.name = some fn := by mojo_entry) :
    ∀ x ∈ ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.effs,
      Kernel.Foot.EffAt F fn args
        (Kernel.pairIx (fun _ => Kernel.cellOf fn L) fun e => e.xor.map (Kernel.wordArg args))
        Kernel.FootBuf.width ((Valuation.entry (c k) n M f).lastWith false l S qb).1
        (vals ((Valuation.entry (c k) n M f).lastWith false l S qb).1
          ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.nodes) x := by
  have hld := Kernel.Foot.load_ints hF hL hn hP h hk hf hM n hp hqb hx hd
    (fun qs y h' => Kernel.Foot.walk_keepsData hF hL hn hP h hk hf hM n hp hqb hx hd hfn qs
      ((List.prefix_append qs [y]).trans h')) hfn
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
  obtain ⟨accs, h1, h2, h3, -⟩ := Kernel.footOf_parts hF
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
        obtain ⟨hlt, hct⟩ := Kernel.Foot.Pre.bound_lt (i := Kernel.cellOf fn L k) hF hP hx hqs
          (hp₂.trans hq₁) hky (fun _ hu => Kernel.isGidxAny_eval hF hL hkn
            (Kernel.noPhi_prefix hx (hp₂.trans hq₁)) hyg hPr hfnV hE hu)
          hgc (by rw [hyy]; exact hty) hdest hsF hrs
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
      · obtain ⟨bx, rfl⟩ := Kernel.wordW_evalBelow hF hL hkn (sc := Kernel.defArgs fn)
          (Kernel.Foot.Pre.defArgs_regs hP h hk hf hfn) hPr hfnV hE 64 (hxq hq₁)
          (fun _ => hld.prefix hq₁) hwW (by rwa [List.take_length])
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
    (hfn : P.entry fn.name = some fn := by mojo_entry)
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
    (hfn : P.entry fn.name = some fn := by mojo_entry) :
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
    (hfn : P.entry fn.name = some fn := by mojo_entry)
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
    (hfn : P.entry fn.name = some fn := by mojo_entry) :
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
    (hfn : P.entry fn.name = some fn := by mojo_entry)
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
