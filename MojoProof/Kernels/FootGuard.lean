import MojoProof.Kernels.FootPtr
import MojoProof.Kernels.FootStep

/-!
# Every path's guard of a footprint's kernel at every start

`Kernel.Foot.guard_of_foot`: for every footprint `Kernel.footOf` gives with no `alloca`, no
buffer both read and written and no path whose last block exits by a `phi`, each path's
`PathGuard` at every thread's entry valuation on every memory of `Kernel.Foot.Keeps`, the premise
`hG` of `Kernel.safe_of_foot`; `Kernel.safe_of_foot_ro`: `Kernel.safe_of_foot` without `hG`.
`Kernel.Foot.block_holds` gives each obligation of a path's block at its entry valuation: its
`.mem` case is `Kernel.Foot.walk_run` with the stores' values (`Kernel.Foot.store_vals`), its
`.bool` case `Kernel.Foot.bool_holds`, its `.ok` case `Kernel.Foot.ok_holds` with the nodes
`Kernel.total` accepts (`Kernel.Foot.total_holds`) and those `Kernel.gepOk` accepts, a buffer's
`getelementptr` at any word (`Kernel.Foot.gep_holds`, through `Kernel.Foot.Pre.gep_ok`).

Instances at vector_addition: `Kernels.vadd_safe_tree` and `Kernels.vadd_foot_step`
(MojoProof/Kernels/VaddFoot.lean, through `Kernel.Foot.guard_of_foot`), and in
MojoProofTest/VaddBlocks.lean `vadd_loads21` and `vadd_fadd21` (`Kernel.Foot.load_words`) and
`vadd_run21` (`Kernel.Foot.store_vals`).
-/

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- **What `Kernel.copyAt` reads**, for every program, kernel, fuel, context `ctx`, statement
`pc` of block `lbl` and pointer operand `p` it accepts: `p` resolves to the register `r` of the
path's start (`Kernel.resolve`), the statement is a load of a `t` through a pointer of space `sp`
with alignment `al` and metadata `md`, `ctx` is one summary, the alignment divides
`2 ^ (P.layout.ptr 0).1`, `r` names parameter `i` (`Kernel.paramOf`), and `Kernel.copyLoad`
accepts the load at that parameter `q`. -/
theorem Kernel.copyAt_some {P : Program} {fn : Func} {fuel : Nat} {ctx : List Summary}
    {lbl pc : Nat} {p : SVal} (h : Kernel.copyAt P fn fuel ctx lbl pc p = true) :
    ∃ r dst vol t sp o al md i q, Kernel.resolve fuel ctx p = some (.inl r) ∧
      fn.stmtAt lbl pc = some ⟨dst, .load vol t (.mk (.ptr sp) o) al, md⟩ ∧ ctx.length = 1 ∧
      2 ^ (P.layout.ptr 0).1 % P.layout.alignOf al t = 0 ∧ Kernel.paramOf fn r = some i ∧
      fn.params[i]? = some q ∧ Kernel.copyLoad P.layout q t sp al md = true := by
  unfold Kernel.copyAt at h
  split at h
  · rename_i hres hst
    simp only [Bool.and_eq_true, beq_iff_eq] at h
    obtain ⟨⟨h1, h2⟩, h3⟩ := h
    obtain ⟨i, hi, h3⟩ := (Option.any_eq_true _ _).1 h3
    obtain ⟨q, hq, h4⟩ := (Option.any_eq_true _ _).1 h3
    exact ⟨_, _, _, _, _, _, _, _, i, q, hres, hst, h1, h2, hi, hq, h4⟩
  · cases h

/-- **A copy's load in a path's first block reads the argument**, for every footprint: for
every program `P`, kernel `fn` that is its entry of its name (`hfn`, an auto-param), arguments
`args` and memory `m` of `F.Pre`, start `(g, c)`, thread `k` of `g` with frame `f`, memory `M`
that has each block of the start's memory that thread `k` owns (`hM`), step count `n`, fuel,
summary `S`, and load statement `pc` of block `lbl` through `p` that `Kernel.copyAt` accepts in
the context `[S]`: the node `SNode.load lbl pc p` at thread `k`'s entry valuation on `M` has a
value, at every node values `vs` (`Kernel.copyLoad_start`, the round trip
`Kernel.Foot.Pre.copy_round`). -/
theorem Kernel.Foot.copy_val {P : Program} {fn : Func} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid}
    {c : Nat → Ctx} (hP : F.Pre fn P.layout args m)
    (h : Grid.start P fn L args m ch oracle = .ok (g, c)) {k : Nat} (hk : k < g.threads.size)
    {f : Frame} (hf : (Grid.thread g k).frames = [f]) {M : Mem}
    (hM : ∀ b x, g.mem.blocks b = some x → x.owner = .thread k → M.blocks b = some x) (n : Nat)
    {fuel : Nat} {S : Summary} {lbl pc : Nat} {p : SVal}
    (hc : Kernel.copyAt P fn fuel [S] lbl pc p = true)
    (hfn : P.entry fn.name = some fn := by rfl) :
    ∃ v, ∀ vs, (SNode.load lbl pc p).eval (Valuation.entry (c k) n M f) vs = .ok v := by
  obtain ⟨r, dst, vol, t, sp, o, al, md, i, q, hres, hst, -, hal, hpi, hpq, hl⟩ :=
    Kernel.copyAt_some hc
  obtain rfl := Kernel.resolve_single hres
  obtain ⟨hpn, hu⟩ := Kernel.paramOf_some hpi hpq
  obtain ⟨v, hv⟩ : ∃ v, args[i]? = some v := by
    have hi : i < args.length := hP.arity ▸ (List.getElem?_eq_some_iff.1 hpq).1
    exact ⟨_, List.getElem?_eq_getElem hi⟩
  exact ⟨v, fun vs => Kernel.copyLoad_start h hk hf hpq hpn hu hst hl hv
    (Kernel.Foot.Pre.copy_round hP hpq (Kernel.copyLoad_whole hl).1 hv)
    (Nat.dvd_of_mod_eq_zero hal) hM n vs hfn⟩

/-- **A load of a footprint's path that is no struct's has a value**, for every footprint with
no buffer both read and written (`hro`): under the premises of `Kernel.Foot.ElemAt.load_ro`, for
each `load` effect of the last block of `(l, ds, S) :: qb` whose statement in `fn` is not a load
of a struct (`hns`), its node `SNode.load lbl pc p` has a value at that block's entry valuation,
for a load of a float type `.fp ft` a word of `ft`'s width. `Kernel.Foot.acc_ptr` gives the
effect's pointer: not a copy's (`Kernel.Foot.PtrAt`'s register case is of a struct), so thread
`k`'s element of a read buffer, whose load `Kernel.Foot.ElemAt.load_ro` evaluates. -/
theorem Kernel.Foot.load_val {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid}
    {c : Nat → Ctx} (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : noAlloca paths = true) (hro : F.bufs.all (fun e => !(e.reads && e.writes)) = true)
    (hP : F.Pre fn P.layout args m)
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
    {lbl pc : Nat} {p : SVal} (he : SEff.load lbl pc p ∈
        ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.effs)
    (hns : (!(fn.stmtAt lbl pc matches some ⟨_, .load _ (.struct _) _ _, _⟩)) = true)
    (hfn : P.entry fn.name = some fn := by rfl) :
    ∃ v, (SNode.load lbl pc p).eval ((Valuation.entry (c k) n M f).lastWith false l S qb).1
        (vals ((Valuation.entry (c k) n M f).lastWith false l S qb).1
        ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.nodes) = .ok v ∧
      ∀ dst vol ft o al md, fn.stmtAt lbl pc = some ⟨dst, .load vol (.fp ft) o al, md⟩ →
        ∃ b, v = .bits ft.fmt.bitWidth b := by
  obtain ⟨-, -, hfn', -⟩ := Kernel.start_entry h hk hf M n hfn
  have hfq : ((Valuation.entry (c k) n M f).lastWith false l S qb).1.fn = fn :=
      (Valuation.lastWith_k false _ l S qb).2.1.trans hfn'
  obtain ⟨dst, vol, t, sp, pv, al, md, hs, ⟨r, b, -, -, -, fs, rfl⟩ | hE⟩ :=
    Kernel.Foot.acc_ptr hF hL hn hP h hk hf hM n hp hqb hx hd hfn _ he
  · rw [Valuation.stmt, hfq] at hs
    rw [hs] at hns
    simp at hns
  · obtain ⟨v, hv, -, hb⟩ :=
      Kernel.Foot.ElemAt.load_ro hF hL hn hro hP h hk hf hM n hp hqb hx hd hE hs hfn
    refine ⟨v, hv, fun dst' vol' ft o' al' md' hs' => hb ft ?_⟩
    rw [Valuation.stmt, hfq, hs'] at hs
    cases hs
    rfl

/-- **The premises of a path's prefix hold at each shorter prefix**: under the premises of
`Kernel.Foot.acc_ptr` at `qb`, for every prefix `qs` of `qb`: `qs` is a prefix of `q`, the blocks
of `(l, ds, S) :: qs` exit without `phi`s, and its exits go to the next block. -/
theorem Kernel.Foot.prefix_walk {c : Nat → Ctx} {k n : Nat} {M : Mem} {f : Frame} {l : Nat}
    {ds : List Cond} {S : Summary} {q qb qs : List (Nat × List Cond × Summary)}
    (hqb : qb <+: q) (hx : ∀ b ∈ (l, ds, S) :: qb, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (hd : ∀ qs y, qs ++ [y] <+: qb →
      ((Valuation.entry (c k) n M f).lastWith false l S qs).2.2.exit.dest
        ((Valuation.entry (c k) n M f).lastWith false l S qs).1
        (vals ((Valuation.entry (c k) n M f).lastWith false l S qs).1
          ((Valuation.entry (c k) n M f).lastWith false l S qs).2.2.nodes) = some y.1)
    (hqs : qs <+: qb) :
    qs <+: q ∧ (∀ b ∈ (l, ds, S) :: qs, ∀ x d e, b.2.2.exit ≠ .phi x d e) ∧
      ∀ qs' y, qs' ++ [y] <+: qs →
        ((Valuation.entry (c k) n M f).lastWith false l S qs').2.2.exit.dest
          ((Valuation.entry (c k) n M f).lastWith false l S qs').1
          (vals ((Valuation.entry (c k) n M f).lastWith false l S qs').1
            ((Valuation.entry (c k) n M f).lastWith false l S qs').2.2.nodes) = some y.1 :=
  ⟨hqs.trans hqb, fun b hb => hx b (((List.prefix_cons_inj _).2 hqs).subset hb),
    fun qs' y h' => hd qs' y (h'.trans hqs)⟩

/-- **The loads `Kernel.floatV` reads have words at every prefix**, for every footprint with no
buffer both read and written (`hro`): under the premises of `Kernel.Foot.ElemAt.load_ro`, at
every fuel and float type `ft`, for each prefix `qs` of `qb` and `load` node `j` of the last
block of `(l, ds, S) :: qs` that `Kernel.floatV` accepts at depth 0 (a load of `ft` its block's
effects hold), node `j`'s value in that block's node values is a word of `ft`'s width: the
premise `Kernel.floatV_val` asks, from `Kernel.Foot.load_val` at `qs` (`Kernel.vals_ordered`). -/
theorem Kernel.Foot.load_words {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid}
    {c : Nat → Ctx} (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : noAlloca paths = true) (hro : F.bufs.all (fun e => !(e.reads && e.writes)) = true)
    (hP : F.Pre fn P.layout args m)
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
    (hfn : P.entry fn.name = some fn := by rfl) (fuel : Nat) (ft : FloatTy) :
    ∀ qs, qs <+: qb → ∀ j lbl pc p,
      ((Valuation.entry (c k) n M f).lastWith false l S qs).2.2.nodes[j]? = some (.load lbl pc p) →
      Kernel.floatV fn fuel 0 (((l, ds, S) :: qs).map (·.2.2)).reverse ft (.node j) = true →
      ∃ b : BitVec ft.fmt.bitWidth, (vals
          ((Valuation.entry (c k) n M f).lastWith false l S qs).1
          ((Valuation.entry (c k) n M f).lastWith false l S qs).2.2.nodes)[j]?
          = some (.ok (.bits _ b)) := by
  intro qs hqs j lbl pc p hj h0
  obtain ⟨-, -, -, -, -, ho⟩ := Kernel.Foot.entry_words hF hP h hk hf M n hp hqb hfn
  obtain ⟨-, ho'⟩ := Kernel.prefix_blocks hx ho hqs
  have hS := Kernel.ordered_last false (Valuation.entry (c k) n M f) ho'
  obtain ⟨hqs', hx', hd'⟩ := Kernel.Foot.prefix_walk hqb hx hd hqs
  obtain ⟨pre, hpre⟩ := Valuation.lastWith_ctx false (Valuation.entry (c k) n M f) l ds S qs
  unfold Kernel.floatV at h0
  rw [Kernel.nodeOf_self false (Valuation.entry (c k) n M f) fuel hj, hpre] at h0
  simp only [List.head?_cons, Option.any_some, Bool.and_eq_true] at h0
  obtain ⟨he, hty⟩ := h0
  have he' : SEff.load lbl pc p ∈ ((Valuation.entry (c k) n M f).lastWith false l S qs).2.2.effs
      := by simpa using he
  obtain ⟨dst, vol, o, al, md, hst⟩ : ∃ dst vol o al md,
      fn.stmtAt lbl pc = some ⟨dst, .load vol (.fp ft) o al, md⟩ := by
    split at hty
    · rename_i heq
      simp only [decide_eq_true_eq] at hty
      subst hty
      exact ⟨_, _, _, _, _, heq⟩
    · cases hty
  obtain ⟨v, hv, hb⟩ := Kernel.Foot.load_val hF hL hn hro hP h hk hf hM n hp hqs' hx' hd' he'
    (by rw [hst]; rfl) hfn
  obtain ⟨b, rfl⟩ := hb _ _ _ _ _ _ hst
  exact ⟨b, by rw [Kernel.vals_ordered hS hj, hv]⟩

/-- **The stores of a footprint's path store values that encode at their types**, for every
footprint with no buffer both read and written (`hro`): under the premises of
`Kernel.Foot.ElemAt.load_ro`, each `store` effect of the last block of `(l, ds, S) :: qb` has a
value at that block's entry valuation that encodes at its statement's type: the premise `hv`
`Kernel.Foot.walk_run` asks. `Kernel.footOf_store_at` gives the statement's type `t` and
`Kernel.defV`: a word of `t`'s width (`Kernel.wordW_val`), a float of `t` (`Kernel.floatV_val`
on the loads' words, `Kernel.Foot.load_words`), or a `zeroinitializer` of `t` whose zero encodes
at `t` (`Kernel.zeroAt_encode`), the node's value (`Kernel.nodeOf_val`). -/
theorem Kernel.Foot.store_vals {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid}
    {c : Nat → Ctx} (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : noAlloca paths = true) (hro : F.bufs.all (fun e => !(e.reads && e.writes)) = true)
    (hP : F.Pre fn P.layout args m)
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
    ∀ lbl pc v p, SEff.store lbl pc v p ∈
        ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.effs →
      ∃ x, v.eval ((Valuation.entry (c k) n M f).lastWith false l S qb).1 (vals
          ((Valuation.entry (c k) n M f).lastWith false l S qb).1
          ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.nodes) = .ok x ∧
        ∀ dst vol t pv sp pv' al md,
          ((Valuation.entry (c k) n M f).lastWith false l S qb).1.stmt lbl pc
              = some ⟨dst, .store vol (.mk t pv) (.mk (.ptr sp) pv') al, md⟩ →
          (P.layout.encode t x).isSome = true := by
  intro lbl pc v p hs
  obtain ⟨hkn, hPr, hfn', hE, hsc, ho⟩ := Kernel.Foot.entry_words hF hP h hk hf M n hp hqb hfn
  have hfq : ((Valuation.entry (c k) n M f).lastWith false l S qb).1.fn = fn :=
      (Valuation.lastWith_k false _ l S qb).2.1.trans hfn'
  obtain ⟨dst, vol, t, pv, o, al, md, hst, hdef⟩ :=
    Kernel.footOf_store_at hF hp hqb false _ lbl pc v p hs
  suffices hx' : ∃ x, v.eval ((Valuation.entry (c k) n M f).lastWith false l S qb).1
      (vals ((Valuation.entry (c k) n M f).lastWith false l S qb).1
      ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.nodes) = .ok x ∧
      (P.layout.encode t x).isSome = true by
    obtain ⟨x, hx', he⟩ := hx'
    refine ⟨x, hx', fun dst' vol' t' pv₁ sp pv₂ al' md' hs' => ?_⟩
    rw [Valuation.stmt, hfq, hst] at hs'
    cases hs'
    exact he
  unfold Kernel.defV at hdef
  rw [Bool.or_eq_true] at hdef
  rcases hdef with hw | hz
  · cases t with
    | int w =>
      obtain ⟨b, hb⟩ := Kernel.wordW_val hF hL hkn hsc hPr hfn' hE 8 hx ho (by simpa using hw)
      exact ⟨_, hb, by simp [Layout.encode]⟩
    | fp ft =>
      obtain ⟨b, hb⟩ := Kernel.floatV_val 8 hx ho
        (Kernel.Foot.load_words hF hL hn hro hP h hk hf hM n hp hqb hx hd hfn _ ft) hw
      exact ⟨_, hb, by simp [Layout.encode]⟩
    | _ => exact absurd hw Bool.false_ne_true
  · split at hz
    · rename_i lbl' pc' i hnd
      obtain ⟨st, hst', hop, henc⟩ := Kernel.zeroAt_encode hz
      obtain ⟨z, hz', hze⟩ : ∃ z, P.layout.zero t = some z ∧ (P.layout.encode t z).isSome = true
          := by
        cases h0 : P.layout.zero t with
        | none => simp [h0] at henc
        | some z => exact ⟨z, rfl, by simpa [h0] using henc⟩
      obtain ⟨qs, j, -, -, -, e⟩ := Kernel.nodeOf_val hx ho hnd
      obtain ⟨k1, k2, -⟩ := Valuation.lastWith_k false (Valuation.entry (c k) n M f) l S qs
      refine ⟨z, e z ?_, hze⟩
      simp only [SNode.eval, SNode.evalMore, Valuation.stmt, k2, hfn', hst', hop, k1, hPr, hz']
      rfl
    · exact absurd hz Bool.false_ne_true

/-- **A node `Kernel.total` accepts has a value**, for every footprint with no buffer both read
and written (`hro`): under the premises of `Kernel.Foot.ElemAt.load_ro`, at every fuel, each
operand `x` of the last block of `(l, ds, S) :: qb` that `Kernel.total` accepts (at the
footprint's scalars' parameters) has a value at that block's entry valuation. By the node's kind
(`Kernel.nodeOf_val`): an integer operation, `icmp`, cast, special register's call, float
literal or constant (`Kernel.total_val`); a float operation (`Kernel.floatV_val` on the loads'
words, `Kernel.Foot.load_words`); a `getelementptr`, through the pointer of the effect of its
defining block that has it (`Kernel.Foot.acc_ptr` there, `Kernel.resolve_lastWith`); a `load`
not of a struct (`Kernel.Foot.load_val`), or a copy's in the path's first block
(`Kernel.Foot.copy_val`); an `extractvalue` at index 0 of a copy's load of a struct with a first
field (`SNode.extract_load`). -/
theorem Kernel.Foot.total_holds {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid}
    {c : Nat → Ctx} (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : noAlloca paths = true) (hro : F.bufs.all (fun e => !(e.reads && e.writes)) = true)
    (hP : F.Pre fn P.layout args m)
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
    (hfn : P.entry fn.name = some fn := by rfl) {fuel : Nat} {x : SVal}
    (ht : Kernel.total P fn fuel (F.scalars.map (·.param)) (((l, ds, S) :: qb).map (·.2.2)).reverse
      x = true) :
    ∃ v, x.eval ((Valuation.entry (c k) n M f).lastWith false l S qb).1 (vals
        ((Valuation.entry (c k) n M f).lastWith false l S qb).1
        ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.nodes) = .ok v := by
  obtain ⟨hkn, hPr, hfn', hE, hsc, ho⟩ := Kernel.Foot.entry_words hF hP h hk hf M n hp hqb hfn
  have ht0 := ht
  unfold Kernel.total at ht
  split at ht
  all_goals try first
    | exact absurd ht Bool.false_ne_true
    | (rename_i hnd; exact Kernel.total_val hF hL hkn hsc hPr hfn' hE hx ho hnd rfl ht0)
    | exact (Kernel.floatV_val 8 hx ho
        (Kernel.Foot.load_words hF hL hn hro hP h hk hf hM n hp hqb hx hd hfn fuel _) ht).elim
          fun _ hb => ⟨_, hb⟩
  · -- a `getelementptr`: the pointer of an effect of its defining block
    have hr := Kernel.resolve_lastWith (V := Valuation.entry (c k) n M f) (l := l) (ds := ds)
      (S := S) fuel hx x
    split at ht
    · rename_i S' pre' v hres
      simp only [hres] at hr
      obtain ⟨qs, hqs, hc, he⟩ := hr
      obtain ⟨pre, hpre⟩ := Valuation.lastWith_ctx false (Valuation.entry (c k) n M f) l ds S qs
      rw [hpre] at hc
      obtain ⟨rfl, -⟩ := List.cons.inj hc
      obtain ⟨y, hy, hyv⟩ := List.any_eq_true.1 ht
      obtain ⟨hqs', hx', hd'⟩ := Kernel.Foot.prefix_walk hqb hx hd hqs
      have hpa := Kernel.Foot.acc_ptr hF hL hn hP h hk hf hM n hp hqs' hx' hd' hfn y hy
      obtain ⟨w, hw⟩ : ∃ w, v.eval ((Valuation.entry (c k) n M f).lastWith false l S qs).1
          (vals ((Valuation.entry (c k) n M f).lastWith false l S qs).1
          ((Valuation.entry (c k) n M f).lastWith false l S qs).2.2.nodes) = .ok w := by
        cases y with
        | load lbl' pc' p' =>
          simp only [beq_iff_eq] at hyv
          subst hyv
          obtain ⟨_, _, _, _, _, _, _, _, ⟨_, _, _, hpv, _⟩ |
            ⟨_, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, hpv⟩⟩ := hpa
          · exact ⟨_, hpv⟩
          · exact ⟨_, hpv⟩
        | store lbl' pc' x' p' =>
          simp only [beq_iff_eq] at hyv
          subst hyv
          obtain ⟨_, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, hpv⟩ :=
            hpa
          exact ⟨_, hpv⟩
        | _ => simp at hyv
      exact ⟨w, Except.eq_ok_of_toOption (by rw [he, hw]; rfl)⟩
    · exact absurd ht Bool.false_ne_true
  · -- a `load`: a buffer's element, or a copy's in the path's first block
    rename_i c' lbl pc p hnd
    obtain ⟨qs, j, hq, rfl, -, e⟩ := Kernel.nodeOf_val hx ho hnd
    simp only [Bool.and_eq_true, Bool.or_eq_true] at ht
    obtain ⟨he, hc | hns⟩ := ht
    · obtain ⟨-, -, -, -, -, -, -, -, -, -, -, -, hlen, -⟩ := Kernel.copyAt_some hc
      obtain rfl : qs = [] := by simpa using hlen
      obtain ⟨w, hw⟩ := Kernel.Foot.copy_val hP h hk hf (hM.1 k rfl) n hc hfn
      exact ⟨w, e w (hw _)⟩
    · obtain ⟨pre, hpre⟩ := Valuation.lastWith_ctx false (Valuation.entry (c k) n M f) l ds S qs
      rw [hpre] at he
      have he' : SEff.load lbl pc p ∈
          ((Valuation.entry (c k) n M f).lastWith false l S qs).2.2.effs := by simpa using he
      obtain ⟨hqs', hx', hd'⟩ := Kernel.Foot.prefix_walk hqb hx hd hq
      obtain ⟨w, hw, -⟩ :=
        Kernel.Foot.load_val hF hL hn hro hP h hk hf hM n hp hqs' hx' hd' he' hns hfn
      exact ⟨w, e w hw⟩
  · -- an `extractvalue` at index 0 of a copy's load of a struct with a first field
    rename_i c' a hnd
    split at ht
    · rename_i c'' lbl pc p hna
      simp only [Bool.and_eq_true] at ht
      obtain ⟨⟨-, hc⟩, hstr⟩ := ht
      obtain ⟨qs, j, hq, rfl, -, e⟩ := Kernel.nodeOf_val hx ho hnd
      obtain ⟨hx', ho'⟩ := Kernel.prefix_blocks hx ho hq
      obtain ⟨qs', j', -, rfl, -, e'⟩ := Kernel.nodeOf_val hx' ho' hna
      obtain ⟨r, dst, vol, t, sp, o, al, md, -, -, -, hst, hlen, -⟩ := Kernel.copyAt_some hc
      obtain rfl : qs' = [] := by simpa using hlen
      obtain ⟨t0, ts, rfl⟩ : ∃ t0 ts, t = .struct (t0 :: ts) := by
        rw [hst] at hstr
        cases t <;> try simp at hstr
        rename_i fs
        cases fs with
        | nil => simp at hstr
        | cons t0 ts => exact ⟨t0, ts, rfl⟩
      obtain ⟨w, hw⟩ := Kernel.Foot.copy_val hP h hk hf (hM.1 k rfl) n hc hfn
      have hs0 : (Valuation.entry (c k) n M f).stmt lbl pc =
          some ⟨dst, .load vol (.struct (t0 :: ts)) ⟨.ptr sp, o⟩ al, md⟩ := by
        rw [Valuation.stmt, hfn']; exact hst
      obtain ⟨x0, xs, rfl, -⟩ := SNode.extract_load (a := .node 0) (vs := [.ok w]) hs0 (hw _)
        (SVal.eval_node rfl)
      have ha : a.eval ((Valuation.entry (c k) n M f).lastWith false l S qs).1
          (vals ((Valuation.entry (c k) n M f).lastWith false l S qs).1
            ((Valuation.entry (c k) n M f).lastWith false l S qs).2.2.nodes) =
          .ok (.agg (x0 :: xs)) := e' _ (hw _)
      exact ⟨x0, e x0 (by simp [SNode.eval, ha, bind, Except.bind, extractV, pure, Except.pure])⟩
    · exact absurd ht Bool.false_ne_true

/-- **What `Kernel.gepSpace` reads**, for every kernel `fn` and statement `pc` of block `lbl` it
accepts: the statement is a one-index `getelementptr` whose base operand is a pointer of address
space `a`, 0 or 1. -/
theorem Kernel.gepSpace_some {fn : Func} {lbl pc : Nat} (h : Kernel.gepSpace fn lbl pc = true) :
    ∃ dst fl src a pv ix md,
      fn.stmtAt lbl pc = some ⟨dst, .gep fl src (.mk (.ptr a) pv) [ix], md⟩ ∧ (a = 0 ∨ a = 1) := by
  unfold Kernel.gepSpace at h
  split at h
  · rename_i dst fl src a pv ix md hs
    exact ⟨dst, fl, src, a, pv, ix, md, hs, by simpa using h⟩
  · cases h

/-- **A buffer's `getelementptr` at any word has a value**, for every footprint `F`, kernel `fn`,
layout `l`, arguments and memory `m` of `F.Pre`, buffer `e` of `F`, address space `a` of 0 or 1
(`ha`), flags, source type `src` and word `x` of any width `w`: `e`'s argument names a block `c`,
and on every memory of `m`'s shape at `c` (`Mem.SameShape`) the `getelementptr` of `src` from
`⟨c, 0⟩` by `x` in space `a` is some value (a pointer, or poison when a flag's check fails), not
a fault: the block is a global buffer (`F.Pre`'s field `bufs`, `Mem.Buffer.bufferIn`), at which
the pointer has an address (`gep_buffer_ok`), and the shape is all of a memory that `gep` reads
(`gep_shape`). Unlike `Kernel.Foot.Pre.gep_eq`, no bound on `x`. -/
theorem Kernel.Foot.Pre.gep_ok {F : Kernel.Foot} {fn : Func} {l : Layout} {args : List Val}
    {m : Mem} (h : F.Pre fn l args m) {e : Kernel.FootBuf} (he : e ∈ F.bufs) {a : Nat}
    (ha : a = 0 ∨ a = 1) (fl : GepFlags) (src : Ty) {w : Nat} (x : BitVec w) :
    ∃ c, Kernel.argBlock fn args e.param = some c ∧ ∀ M : Mem, m.SameShape (· = c) M →
      ∃ v, gep l M fl src a [.bits w x] (.ptr ⟨c, 0⟩) = .ok v := by
  obtain ⟨c, hc, hB, -⟩ := h.bufs e he
  refine ⟨c, hc, fun M hM => ?_⟩
  obtain ⟨v, hv⟩ := gep_buffer_ok (M := m) (fl := fl) (src := src) (x := x) rfl hB.bufferIn ha
  exact ⟨v, (gep_shape hM (x := .ptr ⟨c, 0⟩) rfl l fl src a _).symm.trans hv⟩

/-- **A node `Kernel.gepOk` accepts has a value**, for every footprint with no `alloca`: for every
program `P`, kernel `fn` that is its entry of its name (`hfn`, an auto-param), list of paths and
footprint `F` that `Kernel.footOf P fn paths` gives (`hF`), launch `L` of `F`'s launch test
(`hL`), paths without `alloca`s (`hn`), arguments `args` and memory `m` of `F.Pre` (`hP`), start
`(g, c)` (`h`), thread `k` of `g` (`hk`) with frame `f` (`hf`), memory `M` of
`Kernel.Foot.Keeps` at `(· = k)` (`hM`), step count `n`, path `(l, ds, S) :: q` of the list
(`hp`), prefix `qb` of `q` (`hqb`) whose blocks, with `(l, ds, S)`, exit without `phi`s (`hx`),
fuel and operand `x` of the last block of `(l, ds, S) :: qb` that `Kernel.gepOk` accepts at the
footprint's scalars' and buffers' parameters (`ht`): `x` has a value at that block's entry
valuation from thread `k`'s on `M`. Its node, of a prefix's last block (`Kernel.nodeOf_val`), is
a one-index `getelementptr` in space 0 or 1 (`Kernel.gepSpace_some`) whose base is a buffer's
pointer at offset 0 (`Kernel.Foot.Pre.base_val`) and whose index is a word
(`Kernel.wordW_val`), on a memory of the start's shape at the buffer's block
(`Kernel.Foot.Pre.start_shape`, `Kernel.lastWith_sameShape`): some value
(`Kernel.Foot.Pre.gep_ok`, `SNode.eval_gep_at`). No premise on the path's branches. -/
theorem Kernel.Foot.gep_holds {P : Program} {fn : Func}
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
    (hfn : P.entry fn.name = some fn := by rfl) {fuel : Nat} {x : SVal}
    (ht : Kernel.gepOk P fn fuel (F.scalars.map (·.param)) (F.bufs.map (·.param))
      (((l, ds, S) :: qb).map (·.2.2)).reverse x = true) :
    ∃ v, x.eval ((Valuation.entry (c k) n M f).lastWith false l S qb).1 (vals
        ((Valuation.entry (c k) n M f).lastWith false l S qb).1
        ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.nodes) = .ok v := by
  obtain ⟨hkn, hPr, hfn', hE, hsc, ho⟩ := Kernel.Foot.entry_words hF hP h hk hf M n hp hqb hfn
  unfold Kernel.gepOk at ht
  split at ht
  · rename_i c' lbl pc base idx hnd
    simp only [Bool.and_eq_true] at ht
    obtain ⟨⟨hsp, hbp⟩, hiw⟩ := ht
    obtain ⟨qs, j, hq, rfl, -, e⟩ := Kernel.nodeOf_val hx ho hnd
    obtain ⟨hx', ho'⟩ := Kernel.prefix_blocks hx ho hq
    obtain ⟨hk₁, hfn₁, -⟩ := Valuation.lastWith_k false (Valuation.entry (c k) n M f) l S qs
    obtain ⟨dst, fl, src, a, pv, ix, md, hst, ha⟩ := Kernel.gepSpace_some hsp
    -- the base: the pointer of a buffer of the footprint
    obtain ⟨i, hbi, hbs⟩ : ∃ i, Kernel.bufParam P.layout fn fuel
        (((l, ds, S) :: qs).map (·.2.2)).reverse base = some i ∧
        (F.bufs.map (·.param)).contains i = true := by
      cases hb : Kernel.bufParam P.layout fn fuel (((l, ds, S) :: qs).map (·.2.2)).reverse base with
      | none => rw [hb] at hbp; cases hbp
      | some i => rw [hb] at hbp; exact ⟨i, rfl, hbp⟩
    obtain ⟨e', heF, rfl⟩ : ∃ e' ∈ F.bufs, e'.param = i := by simpa using hbs
    -- the index: a word
    obtain ⟨w, hw⟩ := Option.isSome_iff_exists.1 hiw
    obtain ⟨b, hb⟩ := Kernel.wordW_val hF hL hkn hsc hPr hfn' hE 8 hx' ho' hw
    -- the `getelementptr` has a value on every memory of the buffer's shape, as the walk's is
    obtain ⟨cb, hcb, hg⟩ := Kernel.Foot.Pre.gep_ok hP heF ha fl src b
    have hbase := Kernel.Foot.Pre.base_val hP h hk hf (hM.1 k rfl) n hx' ho' hbi hcb hfn
    obtain ⟨cb', hcb', ⟨xblk, hxblk, -⟩, -⟩ := hP.bufs e' heF
    rw [hcb, Option.some.injEq] at hcb'
    subst hcb'
    obtain ⟨bs, hMb, -⟩ := hM.2 e' heF cb hcb xblk (Grid.start_blocks h hxblk)
    have hsh : m.SameShape (· = cb) (Valuation.entry (c k) n M f).mem := by
      rintro b' rfl
      rw [Kernel.Foot.Pre.start_shape hP heF hcb h b' rfl, Grid.start_blocks h hxblk]
      show _ = (M.blocks b').map Block.shape
      rw [hMb]
      rfl
    have hal : ∀ x ∈ qs, SEff.allocates x.2.2.effs = false := fun x hx =>
      noAlloca_mem hn hp x (List.mem_cons_of_mem _ ((hq.trans hqb).subset hx))
    have hS : SEff.allocates S.effs = false := noAlloca_mem hn hp _ List.mem_cons_self
    obtain ⟨v, hv⟩ := hg _ (Kernel.lastWith_sameShape hsh false l S qs hS hal)
    exact ⟨v, e v (SNode.eval_gep_at (hfn₁.trans hfn') (by rw [hk₁]; exact hPr) hst hb hbase hv)⟩
  · exact absurd ht Bool.false_ne_true

/-- **Each obligation of a footprint's path's block holds at its entry valuation**, for every
footprint with no `alloca` and no buffer both read and written: for every program `P`, kernel
`fn` that is its entry of its name (`hfn`, an auto-param), list of paths and footprint `F` that
`Kernel.footOf P fn paths` gives (`hF`), launch `L` of `F`'s launch test (`hL`), paths without
`alloca`s (`hn`), buffers none of which is both read and written (`hro`), arguments `args` and
memory `m` of `F.Pre` (`hP`), start `(g, c)` (`h`), thread `k` of `g` (`hk`) with frame `f`
(`hf`), memory `M` of `Kernel.Foot.Keeps` at `(· = k)` (`hM`), step count `n`, path
`(l, ds, S) :: q` of the list (`hp`) and prefix `qb` of `q` (`hqb`) whose blocks, with
`(l, ds, S)`, exit without `phi`s (`hx`) and whose exits go to the next block from thread `k`'s
entry valuation on `M` (`hd`): each condition of the last block of `(l, ds, S) :: qb` holds at
that block's entry valuation. -/
theorem Kernel.Foot.block_holds {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid}
    {c : Nat → Ctx} (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : noAlloca paths = true) (hro : F.bufs.all (fun e => !(e.reads && e.writes)) = true)
    (hP : F.Pre fn P.layout args m)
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
    ∀ d ∈ (((l, ds, S) :: qb).getLast (List.cons_ne_nil _ _)).2.1,
      d.Holds ((Valuation.entry (c k) n M f).lastWith false l S qb).1
        (vals ((Valuation.entry (c k) n M f).lastWith false l S qb).1
          ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.nodes) := by
  intro d hd'
  have hok := Kernel.footOf_obl_at hF hp hqb false (Valuation.entry (c k) n M f) d hd'
  match d, hd', hok with
  | .mem es, _, hok =>
    have he : es = ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.effs := by
      simpa [Kernel.oblOk] using hok
    subst he
    exact Kernel.Foot.walk_run hF hL hn hP h hk hf hM n hp hqb hx hd
      (Kernel.Foot.store_vals hF hL hn hro hP h hk hf hM n hp hqb hx hd hfn) hfn
  | .ok x, hd', _ =>
    rcases Kernel.Foot.ok_holds hF hL hP h hk hf M n hp hqb hx hfn hd' with hv | ht | hg
    · exact hv
    · exact Kernel.Foot.total_holds hF hL hn hro hP h hk hf hM n hp hqb hx hd hfn ht
    · exact Kernel.Foot.gep_holds hF hL hn hP h hk hf hM n hp hqb hx hfn hg
  | .bool x, hd', _ =>
    obtain ⟨b, hb⟩ := Kernel.Foot.bool_holds hF hL hP h hk hf M n hp hqb hx hfn hd'
    exact ⟨1, b, hb⟩

/-- **Every path's guard of a footprint's kernel at every start**, for every footprint with no
`alloca`, no buffer both read and written and no path whose last block exits by a `phi`: for
every program `P`, kernel `fn` that is its entry of its name (`hfn`, an auto-param), list of
paths and footprint `F` that `Kernel.footOf P fn paths` gives (`hF`), paths without `alloca`s
(`hn`), buffers none of which is both read and written (`hro`: a buffer's load reads the
caller's bytes, `Kernel.Foot.ElemAt.load_ro`), paths none of whose last block exits by a `phi`
(`hr`: no path's last block exits by a branch into a block that begins with a `phi`,
`Exit.phi`, as an acyclic join's can; the blocks before a path's last have no `phi` exit by
`Kernel.footOf_phi`; `hr` is no loop test, and no premise here excludes a loop: in
`Kernel.safe_of_foot_ro` the finite tree of paths, `ht` with the entry check `hc`, does), launch
`L` of `F`'s launch test (`hL`) and arguments `args` and memory `m` of `F.Pre` (`hP`): at every
address choice and oracle whose start gives `(g, c)`, for every thread `k` of `g` with frame
`f`, memory `M` of `Kernel.Foot.Keeps` at `(· = k)` and step count
`n`, each path of the list has its `PathGuard` at thread `k`'s entry valuation on `M` at `n`
(`Kernel.Foot.block_holds` at each prefix of the walk, `PathGuard.of_walk`). -/
theorem Kernel.Foot.guard_of_foot {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} (hF : Kernel.footOf P fn paths = some F)
    (hn : noAlloca paths = true) (hro : F.bufs.all (fun e => !(e.reads && e.writes)) = true)
    (hr : (paths.all fun p => p.getLast?.all fun b => !(b.2.2.exit matches .phi ..)) = true)
    (hL : F.launch L = true) (hP : F.Pre fn P.layout args m)
    (hfn : P.entry fn.name = some fn := by rfl) :
    ∀ ch ω g c, Grid.start P fn L args m ch ω = .ok (g, c) →
      ∀ k < g.threads.size, ∀ M f, Kernel.Foot.Keeps F fn args g.mem (· = k) M →
        (Grid.thread g k).frames = [f] →
        ∀ n, ∀ p ∈ paths, PathGuard false (Valuation.entry (c k) n M f) p := by
  intro ch ω g c h k hk M f hM hf n p hp
  match p, hp with
  | [], _ => trivial
  | (l, ds, S) :: q, hp =>
    -- the blocks before a path's last have no `phi` exit (`Kernel.footOf_phi`); the last
    -- block's is the premise `hr`
    have hx : ∀ qb, qb <+: q → ∀ b ∈ (l, ds, S) :: qb, ∀ x d e, b.2.2.exit ≠ .phi x d e := by
      intro qb hqb b hb x d e he
      have hb' : b ∈ (l, ds, S) :: q := by
        obtain ⟨t, rfl⟩ := hqb
        simp only [List.mem_cons, List.mem_append] at hb ⊢
        tauto
      have hsplit := List.dropLast_append_getLast (List.cons_ne_nil (l, ds, S) q)
      rw [← hsplit, List.mem_append, List.mem_singleton] at hb'
      rcases hb' with hb' | rfl
      · exact Kernel.footOf_phi hF hp b hb' x d e he
      · have := List.all_eq_true.1 hr _ hp
        rw [List.getLast?_eq_some_getLast (List.cons_ne_nil _ _)] at this
        simp [he] at this
    refine PathGuard.of_walk
      (Kernel.Foot.block_holds (qb := []) hF hL hn hro hP h hk hf hM n hp (List.nil_prefix)
        (hx [] List.nil_prefix) (fun qs y hq => absurd (List.eq_nil_of_prefix_nil hq)
          (by simp)) hfn) fun i hi hw hd => ?_
    have hqb : q.take (i + 1) <+: q := List.take_prefix _ _
    have hdi := WalkWith.dests hw
    have hd' : ∀ qs y, qs ++ [y] <+: q.take (i + 1) →
        ((Valuation.entry (c k) n M f).lastWith false l S qs).2.2.exit.dest
          ((Valuation.entry (c k) n M f).lastWith false l S qs).1
          (vals ((Valuation.entry (c k) n M f).lastWith false l S qs).1
            ((Valuation.entry (c k) n M f).lastWith false l S qs).2.2.nodes) = some y.1 := by
      intro qs y hq
      rw [List.take_succ_eq_append_getElem hi] at hq
      rcases List.prefix_concat_iff.1 hq with he | hq
      · obtain ⟨rfl, hy⟩ := List.append_inj' he rfl
        rw [List.singleton_inj.1 hy]
        exact hd
      · exact hdi qs y hq
    have := Kernel.Foot.block_holds hF hL hn hro hP h hk hf hM n hp hqb (hx _ hqb) hd' hfn
    rw [List.take_succ_eq_append_getElem hi, Valuation.lastWith_append] at this ⊢
    generalize q[i] = b at this ⊢
    obtain ⟨li, dsi, Si⟩ := b
    intro d hd''
    exact this d (by simpa using hd'')

/-- **`Kernel.safe_of_foot` without its premise `hG`**, for every footprint with no `alloca`, no
buffer both read and written and no path whose last block exits by a `phi`: under
`Kernel.safe_of_foot`'s other premises (the footprint `hF`, the entry's paths `hc` as a tree
`ht` without `alloca`s `hn`, the launch `hL`, the caller's side `hP`, the module's check `hf`, its
globals `hg`, and the auto-params `hfn`, `fn` its entry of its name, and `hsh`, the shared memory
placeable), with `hro` (no buffer both read and written) and `hr` (no path's last block exits by a
branch into a block that begins with a `phi`, `Exit.phi`, as an acyclic join's can: no loop
test; the finite tree of paths, `ht` with the entry check `hc`, is what excludes a loop), the
kernel is `Kernel.Safe` at the launch:
`Kernel.Foot.guard_of_foot` gives `hG`. A corollary of `Kernel.safe_of_foot`. -/
theorem Kernel.safe_of_foot_ro {F : Kernel.Foot} {prog : Program} {fn : Func} {L : Launch}
    {args : List Val} {m : Mem} {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop}
    {paths : List (List (Nat × List Cond × Summary))}
    (hF : Kernel.footOf prog fn paths = some F)
    (hc : coversEntryWith false prog fn paths = true) (ht : pathTree paths = true)
    (hn : noAlloca paths = true) (hro : F.bufs.all (fun e => !(e.reads && e.writes)) = true)
    (hr : (paths.all fun p => p.getLast?.all fun b => !(b.2.2.exit matches .phi ..)) = true)
    (hL : F.launch L = true) (hP : F.Pre fn prog.layout args m)
    (hf : fn.check prog.module = .ok ())
    (hg : ∀ g ∈ prog.module.globals.toList,
      g.addrSpace = 3 ∧ (g.init = none ∧ g.isConst = false ∨ g.init = some .undef))
    (hfn : prog.entry fn.name = some fn := by rfl)
    (hsh : sharedFits prog.layout prog.module.globals.toList L.dynShared = true := by rfl) :
    Kernel.Safe prog fn L args m adm (fun m => some m.blocks) :=
  Kernel.safe_of_foot hF hc ht hn hL hP hf hg (fun ch ω g c h k hk M f hM hf =>
    Kernel.Foot.guard_of_foot hF hn hro hr hL hP hfn ch ω g c h k hk M f hM hf 0) hfn hsh

end MojoProof.Sym
