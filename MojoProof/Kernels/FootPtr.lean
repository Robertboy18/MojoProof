import MojoProof.Kernels.FootHold

/-!
# The pointer of each access of a footprint's path

For every footprint `Kernel.footOf` gives, each effect of a block a path reaches has its pointer,
with no premise on the value of any operand (docs/proofs/safe.md, "The theorem over a launch
family (plan)"):

* `Kernel.resolve_inl`: an operand that `Kernel.resolve` reads as a register of the path's start
  is a register; `Kernel.pathObls_ordered`: each block of a path whose obligations
  `Kernel.pathObls` accepts is ordered (`Kernel.ordered`); `Kernel.pathObls_append`: the check
  of two paths joined; `Kernel.footOf_obl_at`: each condition of the last block of a path's
  prefix passes `Kernel.oblOk` at the prefix's summaries. Hence, at a thread's entry valuation at
  a start, with `Kernel.Foot.entry_words` (`Kernel.wordW_val`'s premises there, the scalars'
  widths by `Kernel.footOf_scalar_ty`): `Kernel.Foot.bool_holds`, each branch condition
  (`Cond.bool`) of that block is an `i1` word at the block's entry valuation
  (`Kernel.condDef_val`), and `Kernel.Foot.ok_holds`, each operand obligation (`Cond.ok`) has a
  value or is a node `Kernel.total` or `Kernel.gepOk` accepts.
* `Kernel.Foot.ElemAt`: an access's pointer is thread `k`'s element of a buffer of the footprint
  that reads or writes it, at the buffer's block and `k` times the access type's stored size,
  with `k` below the buffer's count; `Kernel.Foot.PtrAt`: each `load` and `store` of a block has
  its statement and such a pointer, or, for a `load`, a register holding a pointer at offset 0 to
  a block no buffer's argument names (it does not say the block is a `byval` copy).
* `Kernel.Foot.acc_ptr`: under `Kernel.Foot.effAt_reach`'s premises, each effect of the last
  block of a path's prefix has its pointer (`Kernel.Foot.PtrAt`): the index's value is a word
  (`Kernel.indexKey_val`), the thread's cell below the count of the guard the path takes
  (`Kernel.indexKey_gidx`, `Kernel.Foot.Pre.taken_lt`), the base the buffer's pointer at offset 0
  (`Kernel.Foot.Pre.base_val`), and the `getelementptr` the element's
  (`Kernel.Foot.Pre.gep_node`).
* `Kernel.Foot.ElemAt.load`, `Kernel.Foot.ElemAt.load_at`: the `load` node through such a
  pointer of a read buffer is a defined value, a word for a float type, at a memory with each read
  buffer's block of the caller's but for its bytes, those bytes over its extent data
  (`Mem.DataBytes`); the second at a memory with each read buffer's block the caller's itself. A
  buffer only read meets the second at a memory of `Kernel.Foot.Keeps` at the start
  (`Kernel.Foot.Keeps.read_block`); a buffer both read and written meets neither from
  `Kernel.Foot.Keeps`, which lets its bytes be any, `poison` among them.
* `Kernel.Foot.run_ptr`: effects with their pointers run, at a memory with each written
  buffer's block of the caller's but for its bytes, when each store's value has an encoding at
  its type (`Kernel.Foot.Pre.store_at` at the stored size).
* `Kernel.Foot.run_keeps`, `Kernel.Foot.walk_keeps`: such effects, and so the blocks of a path
  before a block, keep each block but for its bytes and each block no written buffer names as it
  is. Hence `Kernel.Foot.ElemAt.load_ro` (a footprint with no buffer both read and written: each
  load of a buffer along a path is defined) and `Kernel.Foot.walk_run` (a path's block's effects
  run when its stores' values encode). `Kernel.pathStores_append`: the store check of two paths
  joined; `Kernel.footOf_store_at`: each store of that block is a `store` statement's, its value
  one `Kernel.defV` accepts.

For every footprint and every start of a launch of its launch test. Instances:
`MojoProofTest.VaddBlocks.vadd_ptr21`, `vadd_loads21` (`Kernel.Foot.ElemAt.load_ro`, through
`Kernel.Foot.load_words`) and `vadd_run21` (`Kernel.Foot.walk_run`), at vector_addition's block 21,
`MojoProofTest.FootVals.vadd_obl21` (`Kernel.footOf_obl_at`), and
`MojoProofTest.VaddBlocks.vadd_entry_holds` (`Kernel.Foot.bool_holds`, at its entry block), and
`MojoProofTest.FootVals.vadd_ok21` (`Kernel.Foot.ok_holds`, at its block 21), and
`MojoProofTest.FootVals.vadd_store21` (`Kernel.footOf_store_at`, at its block 21).
No module of the witness check imports this one.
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

/-- **`Kernel.pathObls` of two paths joined**: for every program, kernel, fuel, parameters `sc`
and `bs`, summaries `pre` before and paths `xs`, `ys`, the check of `xs ++ ys` is the check of
`xs` and that of `ys` after `xs`'s summaries (latest first). -/
theorem Kernel.pathObls_append {P : Program} {fn : Func} {fuel : Nat} {sc bs : List Nat} :
    ∀ {pre : List Summary} {xs ys : List (Nat × List Cond × Summary)},
      Kernel.pathObls P fn fuel sc bs pre (xs ++ ys) =
        (Kernel.pathObls P fn fuel sc bs pre xs &&
          Kernel.pathObls P fn fuel sc bs ((xs.map (·.2.2)).reverse ++ pre) ys)
  | _, [], _ => by simp [Kernel.pathObls]
  | pre, (l, ds, S) :: xs, ys => by
    simp only [List.cons_append, Kernel.pathObls, List.map_cons, List.reverse_cons,
      List.append_assoc]
    rw [Kernel.pathObls_append]
    simp only [Bool.and_assoc, List.nil_append]

/-- **The obligations of a path's prefix's last block pass `Kernel.oblOk`**, for every
footprint `Kernel.footOf` gives, path `(l, ds, S) :: q` of its list, prefix `qb` of `q` and
valuation `V`: each condition of the last block of `(l, ds, S) :: qb` passes `Kernel.oblOk` at
fuel the path's length plus one, the footprint's scalars' and buffers' parameters, the prefix's
summaries (latest first) and the effects of the summary `V.lastWith` reaches
(`Kernel.footOf_obls`). -/
theorem Kernel.footOf_obl_at {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot}
    (hF : Kernel.footOf P fn paths = some F) {l : Nat} {ds : List Cond} {S : Summary}
    {q : List (Nat × List Cond × Summary)} (hp : (l, ds, S) :: q ∈ paths)
    {qb : List (Nat × List Cond × Summary)} (hqb : qb <+: q) (contract : Bool) (V : Valuation) :
    ∀ d ∈ (((l, ds, S) :: qb).getLast (List.cons_ne_nil _ _)).2.1,
      Kernel.oblOk P fn (((l, ds, S) :: q).length + 1) (F.scalars.map (·.param))
        (F.bufs.map (·.param))
        (((l, ds, S) :: qb).map (·.2.2)).reverse (V.lastWith contract l S qb).2.2.effs d =
        true := by
  intro d hd
  obtain ⟨hO, -⟩ := Kernel.footOf_obls hF hp
  generalize ((l, ds, S) :: q).length + 1 = fu at hO ⊢
  obtain ⟨rest, hr⟩ := hqb
  rw [← hr, ← List.cons_append, Kernel.pathObls_append, Bool.and_eq_true] at hO
  have hO := hO.1
  obtain ⟨pre, hpre⟩ := Valuation.lastWith_ctx contract V l ds S qb
  generalize hb : ((l, ds, S) :: qb).getLast (List.cons_ne_nil _ _) = b at hd
  have hsplit := List.dropLast_append_getLast (List.cons_ne_nil (l, ds, S) qb)
  rw [hb] at hsplit
  rw [← hsplit, Kernel.pathObls_append, Bool.and_eq_true] at hO
  obtain ⟨li, dsi, Si⟩ := b
  have hO := hO.2
  simp only [Kernel.pathObls, Bool.and_eq_true, Bool.and_true, List.all_eq_true] at hO
  rw [← hsplit] at hpre ⊢
  simp only [List.map_append, List.map_cons, List.map_nil, List.reverse_append,
    List.reverse_cons, List.reverse_nil, List.nil_append, List.singleton_append,
    List.cons.injEq] at hpre ⊢
  rw [← hpre.1]
  simpa using hO.2 d hd

/-- **A thread's entry valuation at a start meets `Kernel.wordW_val`'s premises along a prefix of
a footprint's path**, for every program `P`, kernel `fn` that is its entry of its name (`hfn`),
list of paths, footprint `F` that `Kernel.footOf P fn paths` gives, arguments `args` and memory
`m` of its caller's side (`Kernel.Foot.Pre`), launch, address choice and oracle whose start
gives `(g, c)`, thread `k` of `g` with frame `f`, memory `M`, step count `n`, path
`(l, ds, S) :: q` of the list and prefix `qb` of `q`: `k` is below the launch's thread count;
thread `k`'s entry valuation on `M` runs `fn` of `P` in `L.env k` (`Kernel.start_entry`); there
each register naming a scalar's parameter holds a word of the parameter's width
(`Kernel.Foot.Pre.scalar_regs`, `Kernel.footOf_scalar_ty`); and the blocks of
`(l, ds, S) :: qb` are ordered (`Kernel.pathObls_ordered`). -/
theorem Kernel.Foot.entry_words {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid}
    {c : Nat → Ctx} (hF : Kernel.footOf P fn paths = some F) (hP : F.Pre fn P.layout args m)
    (h : Grid.start P fn L args m ch oracle = .ok (g, c)) {k : Nat} (hk : k < g.threads.size)
    {f : Frame} (hf : (Grid.thread g k).frames = [f]) (M : Mem) (n : Nat) {l : Nat}
    {ds : List Cond} {S : Summary} {q : List (Nat × List Cond × Summary)}
    (hp : (l, ds, S) :: q ∈ paths) {qb : List (Nat × List Cond × Summary)} (hqb : qb <+: q)
    (hfn : P.entry fn.name = some fn := by rfl) :
    k < volume L.grid * volume L.block ∧ (Valuation.entry (c k) n M f).ctx.prog = P ∧
      (Valuation.entry (c k) n M f).fn = fn ∧ (Valuation.entry (c k) n M f).ctx.env = L.env k ∧
      (∀ r q' w, Kernel.paramOf fn r = some q' → (F.scalars.map (·.param)).contains q' = true →
        fn.params[q']?.map (·.ty) = some (.int w) →
        ∃ b : BitVec w, (Valuation.entry (c k) n M f).regs r = some (.bits w b)) ∧
      ∀ b ∈ (l, ds, S) :: qb, Kernel.ordered b.2.2 = true := by
  obtain ⟨hn, hPr, hfn', hE, -, hregs⟩ := Kernel.start_entry h hk hf M n hfn
  refine ⟨hn, hPr, hfn', hE, fun r q' w hq hc ht => ?_, ?_⟩
  · obtain ⟨t, f', h1, h2, hr⟩ := Kernel.Foot.Pre.scalar_regs hF hP h hfn k hk
    have e : f' = f := by
      simp only [Grid.thread, h1, h2] at hf
      exact (List.cons.inj hf).1
    subst e
    obtain ⟨s, hs, rfl⟩ : ∃ s ∈ F.scalars, s.param = q' := by simpa using hc
    rw [Kernel.footOf_scalar_ty hF s hs] at ht
    simp only [Option.some.injEq, Ty.int.injEq] at ht
    subst ht
    obtain ⟨v, -, -, hv⟩ := hr s hs r hq
    exact ⟨v, by rw [hregs]; exact hv⟩
  · obtain ⟨hO, -⟩ := Kernel.footOf_obls hF hp
    generalize ((l, ds, S) :: q).length + 1 = fu at hO
    obtain ⟨rest, hr⟩ := hqb
    rw [← hr, ← List.cons_append, Kernel.pathObls_append, Bool.and_eq_true] at hO
    exact Kernel.pathObls_ordered hO.1

/-- **Each branch condition of a footprint's path's block is an `i1` word at every start**, for
every program `P`, kernel `fn` that is its entry of its name (`hfn`), list of paths, footprint `F`
that `Kernel.footOf P fn paths` gives, launch `L` of its launch test, arguments `args` and memory
`m` of its caller's side (`Kernel.Foot.Pre`), address choice and oracle whose start gives
`(g, c)`, thread `k` of `g` with frame `f`, memory `M`, step count `n`, path `(l, ds, S) :: q` of
the list and prefix `qb` of `q` whose blocks, `(l, ds, S)`'s and `qb`'s, have no `phi` exit
(`hx`): each condition `Cond.bool x` of the last block of `(l, ds, S) :: qb` is an `i1` word at
that block's entry valuation from thread `k`'s on `M` (`Valuation.lastWith`). The check reads
`x` by `Kernel.condDef` (`Kernel.footOf_obl_at`); `Kernel.condDef_val` gives the word at the
premises `Kernel.Foot.entry_words` gives. No premise on `M` (`Kernel.condDef_val` asks none). -/
theorem Kernel.Foot.bool_holds {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid}
    {c : Nat → Ctx} (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hP : F.Pre fn P.layout args m)
    (h : Grid.start P fn L args m ch oracle = .ok (g, c)) {k : Nat} (hk : k < g.threads.size)
    {f : Frame} (hf : (Grid.thread g k).frames = [f]) (M : Mem) (n : Nat) {l : Nat}
    {ds : List Cond} {S : Summary} {q : List (Nat × List Cond × Summary)}
    (hp : (l, ds, S) :: q ∈ paths) {qb : List (Nat × List Cond × Summary)} (hqb : qb <+: q)
    (hx : ∀ b ∈ (l, ds, S) :: qb, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (hfn : P.entry fn.name = some fn := by rfl) {x : SVal}
    (hd : Cond.bool x ∈ (((l, ds, S) :: qb).getLast (List.cons_ne_nil _ _)).2.1) :
    ∃ b, x.eval ((Valuation.entry (c k) n M f).lastWith false l S qb).1
      (vals ((Valuation.entry (c k) n M f).lastWith false l S qb).1
        ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.nodes) = .ok (.bits 1 b) := by
  have hok := Kernel.footOf_obl_at hF hp hqb false (Valuation.entry (c k) n M f) _ hd
  simp only [Kernel.oblOk] at hok
  obtain ⟨hn, hPr, hfn', hE, hsc, ho⟩ := Kernel.Foot.entry_words hF hP h hk hf M n hp hqb hfn
  exact Kernel.condDef_val hF hL hn hsc hPr hfn' hE hx ho hok

/-- **Each operand obligation of a footprint's path's block has a value at every start, or is a
node `Kernel.total` or `Kernel.gepOk` accepts**, under `Kernel.Foot.bool_holds`'s premises: for
each condition `Cond.ok x` of the last block of `(l, ds, S) :: qb`, either `x` evaluates without a
fault at that block's entry valuation from thread `k`'s on `M` (an integer constant, `null`, or
an operand `Kernel.wordW` reads, a word by `Kernel.wordW_val` at `Kernel.Foot.entry_words`'
premises), or `x` is a node `Kernel.total` accepts at the check's fuel (the path's length plus
one), the scalars' parameters and the prefix's summaries, the latest first, or one
`Kernel.gepOk` accepts there at the buffers' parameters too (`Kernel.oblOk`'s last two cases,
whose values are not proved here). -/
theorem Kernel.Foot.ok_holds {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid}
    {c : Nat → Ctx} (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hP : F.Pre fn P.layout args m)
    (h : Grid.start P fn L args m ch oracle = .ok (g, c)) {k : Nat} (hk : k < g.threads.size)
    {f : Frame} (hf : (Grid.thread g k).frames = [f]) (M : Mem) (n : Nat) {l : Nat}
    {ds : List Cond} {S : Summary} {q : List (Nat × List Cond × Summary)}
    (hp : (l, ds, S) :: q ∈ paths) {qb : List (Nat × List Cond × Summary)} (hqb : qb <+: q)
    (hx : ∀ b ∈ (l, ds, S) :: qb, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (hfn : P.entry fn.name = some fn := by rfl) {x : SVal}
    (hd : Cond.ok x ∈ (((l, ds, S) :: qb).getLast (List.cons_ne_nil _ _)).2.1) :
    (∃ v, x.eval ((Valuation.entry (c k) n M f).lastWith false l S qb).1
      (vals ((Valuation.entry (c k) n M f).lastWith false l S qb).1
        ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.nodes) = .ok v) ∨
      Kernel.total P fn (((l, ds, S) :: q).length + 1) (F.scalars.map (·.param))
        (((l, ds, S) :: qb).map (·.2.2)).reverse x = true ∨
      Kernel.gepOk P fn (((l, ds, S) :: q).length + 1) (F.scalars.map (·.param))
        (F.bufs.map (·.param)) (((l, ds, S) :: qb).map (·.2.2)).reverse x = true := by
  have hok := Kernel.footOf_obl_at hF hp hqb false (Valuation.entry (c k) n M f) _ hd
  simp only [Kernel.oblOk, Bool.or_eq_true] at hok
  rcases hok with (((hi | hnull) | hw) | ht) | hg
  · left
    cases x with
    | int w i => exact ⟨_, rfl⟩
    | _ => simp at hi
  · left
    cases x with
    | null => exact ⟨_, rfl⟩
    | _ => simp at hnull
  · left
    obtain ⟨hn, hPr, hfn', hE, hsc, ho⟩ := Kernel.Foot.entry_words hF hP h hk hf M n hp hqb hfn
    obtain ⟨w, hw⟩ := Option.isSome_iff_exists.1 hw
    obtain ⟨b, hb⟩ := Kernel.wordW_val hF hL hn hsc hPr hfn' hE 8 hx ho hw
    exact ⟨_, hb⟩
  · exact .inr (.inl ht)
  · exact .inr (.inr hg)

/-- **An access's pointer is thread `k`'s element of a buffer of the footprint**: for footprint
`F`, kernel `fn`, arguments `args`, layout `l`, thread `k`, valuation `V`, node values `vs`, a
store (`st`) or a load, type `t`, address space `sp`, alignment `al` and pointer operand `p`: a
buffer `e` of `F` that writes (a store) or reads (a load) has an argument naming block `cb`
(`Kernel.argBlock`), space `sp`, 0 or 1, alignment `al = some A`, with `A` dividing `t`'s
positive stored size (`Layout.stored`), `t` a data type (`Kernel.dataTy`), and extent a count
term `cnt` times that size (`.word q` for a word parameter `q`, `.const c` for a literal `c`),
with `k` below `cnt`'s value at `args` (`Kernel.Extent.eval`); and `p` is the pointer `k` times
the size into `cb`. -/
def Kernel.Foot.ElemAt (F : Kernel.Foot) (fn : Func) (args : List Val) (l : Layout) (k : Nat)
    (V : Valuation) (vs : List (Except Fault Val)) (st : Bool) (t : Ty) (sp : Nat)
    (al : Option Nat) (p : SVal) : Prop :=
  ∃ e ∈ F.bufs, ∃ cb A cnt, (if st then e.writes else e.reads) = true ∧
    Kernel.argBlock fn args e.param = some cb ∧ e.space = sp ∧ (sp = 0 ∨ sp = 1) ∧
    al = some A ∧ e.align = A ∧ 0 < l.stored t ∧ A ∣ l.stored t ∧ Kernel.dataTy t = true ∧
    e.extent = .mul cnt (.const (l.stored t)) ∧ k < cnt.eval args ∧
    p.eval V vs = .ok (.ptr ⟨cb, ((k * l.stored t : Nat) : Int)⟩)

-- `Kernel.Foot.ElemAt`'s form before the literal count, at a word parameter `q`, implies it.
example {F : Kernel.Foot} {fn : Func} {args : List Val} {l : Layout} {k : Nat} {V : Valuation}
    {vs : List (Except Fault Val)} {st : Bool} {t : Ty} {sp : Nat} {al : Option Nat} {p : SVal}
    (h : ∃ e ∈ F.bufs, ∃ cb A q, (if st then e.writes else e.reads) = true ∧
      Kernel.argBlock fn args e.param = some cb ∧ e.space = sp ∧ (sp = 0 ∨ sp = 1) ∧
      al = some A ∧ e.align = A ∧ 0 < l.stored t ∧ A ∣ l.stored t ∧ Kernel.dataTy t = true ∧
      e.extent = .mul (.word q) (.const (l.stored t)) ∧ k < Kernel.wordArg args q ∧
      p.eval V vs = .ok (.ptr ⟨cb, ((k * l.stored t : Nat) : Int)⟩)) :
    Kernel.Foot.ElemAt F fn args l k V vs st t sp al p := by
  obtain ⟨e, he, cb, A, q, h⟩ := h
  exact ⟨e, he, cb, A, .word q, h⟩

/-- **An effect has its pointer**, for footprint `F`, kernel `fn`, arguments `args`, layout `l`,
thread `k`, valuation `V` and node values `vs`: a `load` is of a `load` statement of some type
`t`, space `sp` and alignment `al`, through either a register holding a pointer at offset 0 to
a block no buffer's argument names, `t` a struct, or thread `k`'s element of a read buffer
(`Kernel.Foot.ElemAt`); a `store` is of a `store` statement of some type, space and alignment,
through thread `k`'s element of a written buffer; an `alloca` or a lifetime marker has none.
The register case says no more of its block: not that it is a `byval` copy nor that thread `k`
owns it (`Kernel.Foot.acc_ptr` meets it at a copy, `Grid.start_arg`; `Kernel.Foot.run_ptr` needs
only the pointer). -/
def Kernel.Foot.PtrAt (F : Kernel.Foot) (fn : Func) (args : List Val) (l : Layout) (k : Nat)
    (V : Valuation) (vs : List (Except Fault Val)) : SEff → Prop
  | .load lbl pc p => ∃ (dst : Option Nat) (vol : Bool) (t : Ty) (sp : Nat) (pv : Value)
      (al : Option Nat) (md : List (String × Nat)),
      V.stmt lbl pc = some ⟨dst, .load vol t (.mk (.ptr sp) pv) al, md⟩ ∧
      ((∃ r b, p = .reg r ∧ p.eval V vs = .ok (.ptr ⟨b, 0⟩) ∧
          (∀ e ∈ F.bufs, Kernel.argBlock fn args e.param ≠ some b) ∧ ∃ fs, t = .struct fs) ∨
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
(`Kernel.Foot.PtrAt`, layout `P.layout`, element thread `k`'s cell `Kernel.cellOf`),
unconditionally, with no premise on any operand's value. A `load` of a `byval` copy is of a struct
(`Kernel.copyLoad_struct`) through the copy's register, a pointer at offset 0 to a block no buffer's
argument names (`Kernel.Foot.Pre.start_bufs`; the proof's `Grid.start_arg` gives thread `k`'s copy,
which `Kernel.Foot.PtrAt` does not keep). An access of a buffer (`Kernel.accOf`) is through a
one-index `getelementptr` node (`Kernel.nodeOf_val`; each block is ordered,
`Kernel.pathObls_ordered`) whose index is a word (`Kernel.indexKey_val`) with the global index's
key, so the guard the path takes bounds the thread's cell by the count (`Kernel.indexKey_gidx`,
`Kernel.guardsTo_mem`, `Valuation.taken_at_dests`, `Kernel.Foot.Pre.taken_lt`) and the word is the
thread's cell (below `Kernel.countBound`); its base is the buffer's pointer at offset 0
(`Kernel.Foot.Pre.base_val`), so the node is the cell's number of elements into the buffer's block
(`Kernel.Foot.Pre.gep_node`; `F.Pre`'s `nowrap` keeps the offset below `2 ^ 63`), at a buffer of `F`
that covers the access (`Kernel.addBuf_fold`). The premises that carry the weight are `hF` (the
accesses and the guards), `hP`, `hM` and `hd` (the guard taken). -/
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
      Kernel.Foot.PtrAt F fn args P.layout (Kernel.cellOf fn L k)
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
  have place : ∀ {e₀ : Kernel.FootBuf} {s : Option Kernel.FootScalar} {st inv : Bool} {t : Ty}
      {sp : Nat} {al : Option Nat} {p : SVal},
      Kernel.effAcc P fn fuel (Sb :: ((ps₀.map (·.2.2)).reverse ++ []))
        (Kernel.guardsTo [] [] lb ps₀) x = some (some (e₀, s)) →
      Kernel.accOf P fn fuel (Sb :: ((ps₀.map (·.2.2)).reverse ++ []))
        (Kernel.guardsTo [] [] lb ps₀) st inv t sp al p = some (e₀, s) →
      Kernel.Foot.ElemAt F fn args P.layout (Kernel.cellOf fn L k)
        ((Valuation.entry (c k) n M f).lastWith false l S qb).1
        (vals ((Valuation.entry (c k) n M f).lastWith false l S qb).1
          ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.nodes) st t sp al p := by
    intro e₀ s st inv t sp al p hacc ha
    have hmem : (e₀, s) ∈ accs.flatten :=
      List.mem_flatten.2 ⟨ap, hapm, (Kernel.pathAccs_guard hap' rfl hjx hacc).1⟩
    have hsF : ∀ s', s = some s' → s' ∈ F.scalars := by
      rintro s' rfl
      rw [h3, List.mem_eraseDups, List.mem_filterMap]
      exact ⟨_, hmem, rfl⟩
    obtain ⟨e, heF, hce⟩ := hcov _ hmem
    obtain ⟨hcp, hcx, hca, hcs, hcw, -, hcr⟩ := hce
    obtain ⟨a, ctx₁, glbl, gpc, base, idx, res, fl, src, pv, ix, md, kk, tw, cnt, hal', hsp, h64,
      hnd, hst, hpos, hsz, hmod, hbp, hik, hfs, hext, hesp, hea, hwr, -, hdt, hrd⟩ :=
      Kernel.accOf_some ha
    rw [hctx] at hnd
    obtain ⟨qs₁, j₁, hq₁, hc₁, -, hv₁⟩ :=
      Kernel.nodeOf_val (V := Valuation.entry (c k) n M f) hx ho hnd
    subst hc₁
    obtain ⟨hx₁, ho₁⟩ := Kernel.prefix_blocks hx ho hq₁
    have hq₁q : qs₁ <+: q := hq₁.trans hqb
    obtain ⟨hk₁, hfn₁, -⟩ := Valuation.lastWith_k false (Valuation.entry (c k) n M f) l S qs₁
    -- the index is a word, the thread's cell below the guard's count
    obtain ⟨bw, hib, hbeq⟩ := Kernel.indexKey_val (V := Valuation.entry (c k) n M f) hF hL hkn
      hx₁ ho₁ hik hPr hfnV hE
    obtain ⟨ps₂, yg, hp₂, hyg, hky⟩ := Kernel.indexKey_gidx hx₁ hik hib
    obtain ⟨gd, hgd, hgc⟩ := List.exists_of_findSome?_eq_some hfs
    rcases Kernel.guardsTo_mem (ds := dsb) (S := Sb) gd hgd with hgd |
      ⟨ps₁, yy, zz, ps₃, c₀, hs₁, hty, rfl⟩
    · cases hgd
    obtain ⟨qs, hqs, hyy, hcq, hdest⟩ := Valuation.taken_at_dests hd (hsplit.trans hs₁)
    rw [List.append_nil, ← hcq] at hgc
    obtain ⟨hlt, hct⟩ := Kernel.Foot.Pre.bound_lt hF hL hP hkn hx hqs (hp₂.trans hq₁) hPr hfnV
      hE hyg hky hgc (by rw [hyy]; exact hty) hdest hsF hrs
    have htw : ∀ t, tw = some t → Kernel.cellOf fn L k < 2 ^ (t - 1) := fun t ht =>
      lt_of_lt_of_le hlt (hct t ht)
    have hxi : idx.eval ((Valuation.entry (c k) n M f).lastWith false l S qs₁).1
        (vals ((Valuation.entry (c k) n M f).lastWith false l S qs₁).1
          ((Valuation.entry (c k) n M f).lastWith false l S qs₁).2.2.nodes) =
        .ok (.bits 64 (BitVec.ofNat 64 (Kernel.cellOf fn L k))) := by rw [hib, hbeq htw]
    -- the buffer's block, its extent below `2 ^ 63`, its base and its shape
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
    have h63 : Kernel.cellOf fn L k < 2 ^ 63 :=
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
    refine ⟨e, heF, cb, a, cnt, ?_, hcb, hcs.trans hesp, hsp, hal', hca.trans hea, hpos,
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
    refine ⟨r', bb, rfl, Except.eq_ok_of_toOption ey, fun e he hcb => ?_,
      Kernel.copyLoad_struct hl⟩
    have hb := (Kernel.Foot.Pre.start_bufs hP h e he bb hcb _ hblk).1
    simp [byvalBlock] at hb
  · rcases Kernel.effAcc_acc hacc0 with ⟨lbl, pc, p, d, t, sp, o', al, md, rfl, hs, ha⟩ |
      ⟨lbl, pc, v, p, d, t, tv, sp, o', al, md, rfl, hs, ha⟩
    · exact ⟨d, false, t, sp, o', al, md, Valuation.stmt_of_fn hfnb' hs, .inr (place hacc0 ha)⟩
    · exact ⟨d, false, t, tv, sp, o', al, md, Valuation.stmt_of_fn hfnb' hs, place hacc0 ha⟩

-- `Kernel.Foot.acc_ptr`'s 7059b5af form at a kernel without a literal stride
-- (`Kernel.fnStride fn = none`), where a thread's cell is its number (`Kernel.cellOf_none`). With a
-- literal stride the old form is false: MojoProofTest/FootFcrs.lean gives thread 128 the cell 256
-- at a stride of 256 and blocks of 128.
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
    (hst : Kernel.fnStride fn = none) :
    ∀ x ∈ ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.effs,
      Kernel.Foot.PtrAt F fn args P.layout k
        ((Valuation.entry (c k) n M f).lastWith false l S qb).1
        (vals ((Valuation.entry (c k) n M f).lastWith false l S qb).1
          ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.nodes) x := by
  have h' := Kernel.Foot.acc_ptr hF hL hn hP h hk hf hM n hp hqb hx hd hfn
  rwa [Kernel.cellOf_none L hst] at h'

/-- **The load of thread `k`'s element of a read buffer is defined**, for every footprint: for
every footprint `F`, kernel `fn`, program `P`, arguments `args` and memory `m` of `F.Pre` (layout
`P.layout`), thread `k`, valuation `V` of program `P` (`hPr`), node values `vs`, statement `pc`
of block `lbl` that loads a `t` through a pointer of space `sp` with alignment `al`, and operand
`p` that is thread `k`'s element of a read buffer (`Kernel.Foot.ElemAt`), if `V`'s memory has
each read buffer's block of `m` but for its bytes and those bytes over the buffer's extent are
data (`hM`, `Mem.DataBytes`): the node `SNode.load lbl pc p` is a defined value `v`
(`Val.defined`), for a float type `t = .fp ft` a word of `ft`'s width. `Kernel.Foot.Pre.load_data`
at the element size `l.stored t`, `SNode.eval_load` (the alignment `some A` with `A` dividing the
positive stored size is `A` itself), `Kernel.load_fp_bits`. `hM`, the premise that carries the
weight, is two per read buffer: its block is `m`'s but for its bytes, and those bytes over its
extent are data. A buffer `F` only reads meets both at a memory of `Kernel.Foot.Keeps` at the
start (its bytes the start's, `m`'s, data by `F.Pre`'s field `data`; `Kernel.Foot.ElemAt.load_at`
on the blocks). A buffer both read and written does not: `Kernel.Foot.Keeps` lets its bytes be
any, `poison` among them, and that the stores before the load keep them data is not proved. -/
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
itself (`hM`: block, bytes and all, as after loads only, `Valuation.after_loads_blocks`), whose
bytes over the extent are data by `F.Pre`'s field `data`. For every footprint, with
`Kernel.Foot.ElemAt.load`'s other premises. A buffer only read has `hM` at a memory of
`Kernel.Foot.Keeps` at the start (`Grid.start_blocks`) and after stores into other blocks; a
buffer both read and written, after a store into it, does not. -/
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

/-- **Effects with their pointers keep the blocks no written buffer names**, for every footprint:
for every footprint `F`, kernel `fn`, arguments `args`, layout `l`, thread `k`, valuation `V`,
node values `vs` and list `es` of effects each with its pointer (`hE`, `Kernel.Foot.PtrAt`), if
`es` run from `M` to `M'` (`SEff.apply` in turn), `M'` has each block of `M` but for its bytes,
and each block that no buffer `F` writes names (`Kernel.argBlock`) as it is: a `load` only logs
(`SEff.apply_load_blocks`), a `store` puts bytes into its block (`Mem.store_blocks_self`) and
keeps the others (`Mem.store_blocks`), its block a written buffer's (`Kernel.Foot.ElemAt`). An
`alloca` or a lifetime marker has no `Kernel.Foot.PtrAt`. -/
theorem Kernel.Foot.run_keeps {F : Kernel.Foot} {fn : Func} {args : List Val} {l : Layout}
    {k : Nat} {V : Valuation} {vs : List (Except Fault Val)} :
    ∀ {es : List SEff}, (∀ x ∈ es, Kernel.Foot.PtrAt F fn args l k V vs x) →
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
        obtain ⟨_, _, _, _, _, _, _, _, hs, e, he, cb, _, _, hw, hcb, -, -, -, -, -, -, -, -, -,
          hpe⟩ := hx
        change e.writes = true at hw
        simp only [SEff.apply, hs] at h₁
        obtain ⟨_, _, h₁⟩ := Except.bind_eq_ok.1 h₁
        obtain ⟨pv, hpv, h₁⟩ := Except.bind_eq_ok.1 h₁
        obtain ⟨q, hq, h₁⟩ := Except.bind_eq_ok.1 h₁
        rw [hpe] at hpv
        cases hpv
        cases hq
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
footprint: under the premises of `Kernel.Foot.acc_ptr` (a footprint `F` of the paths, a launch
of its launch test, paths without `alloca`'s, arguments and memory of `F.Pre`, a start, thread
`k` of it with frame `f`, a memory `M` of `Kernel.Foot.Keeps` at `(· = k)`, a step count `n`, a
path `(l, ds, S) :: q` of the list and a prefix `qb` of `q` whose exits go to the next block
from thread `k`'s entry valuation on `M`, `hd`), the entry memory of the last block of
`(l, ds, S) :: qb` (`Valuation.lastWith`) has each block of `M` but for its bytes, and each block
that no buffer `F` writes names as it is: each block before it ran its effects through their
pointers (`Kernel.Foot.acc_ptr`, `Kernel.Foot.run_keeps`) or faulted and kept `M`'s
(`Valuation.after`). -/
theorem Kernel.Foot.walk_keeps {P : Program} {fn : Func}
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
    have hd' := fun qs' y' (h' : qs' ++ [y'] <+: qs) => hd qs' y'
      (h'.trans (List.prefix_append qs [y]))
    obtain ⟨ih₁, ih₂⟩ := ih hqs hx' hd'
    have hE := Kernel.Foot.acc_ptr hF hL hn hP h hk hf hM n hp hqs hx' hd' hfn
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
  obtain ⟨bs, hbs, hkeep⟩ := hM.2 e he _ hcb blk (Grid.start_blocks h hb)
  rw [hkeep hw] at hbs
  rw [hbs, hb]

/-- **The load of an element of a buffer only read is defined along a path**, for every
footprint with no buffer both read and written (`hro`): under the premises of
`Kernel.Foot.walk_keeps`, at the last block of `(l, ds, S) :: qb` (`Valuation.lastWith`), for
every node values `vs`, statement `pc` of block `lbl` that loads a `t` through a pointer of space
`sp` with alignment `al`, and operand `p` that is element `j` of a read buffer
(`Kernel.Foot.ElemAt`, which `Kernel.Foot.acc_ptr` gives at a `load` effect through a buffer, at
thread `k`'s cell `Kernel.cellOf`):
the node `SNode.load lbl pc p` is a defined value, for a float type `t = .fp ft` a word of `ft`'s
width. `Kernel.Foot.ElemAt.load_at`: each read buffer's block is the caller's there, since no
written buffer names it (`hro`, `F.Pre`'s field `apart`), so the blocks before kept it
(`Kernel.Foot.walk_keeps`), and `Kernel.Foot.Keeps` kept it at `M`
(`Kernel.Foot.Keeps.read_block`). A footprint with a buffer both read and written fails `hro`:
its loads are not covered here. -/
theorem Kernel.Foot.ElemAt.load_ro {P : Program} {fn : Func}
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
    {vs : List (Except Fault Val)} {t : Ty} {sp : Nat} {al : Option Nat} {p : SVal} {j : Nat}
    (hE : Kernel.Foot.ElemAt F fn args P.layout j
      ((Valuation.entry (c k) n M f).lastWith false l S qb).1 vs false t sp al p)
    {lbl pc : Nat} {dst : Option Nat} {vol : Bool} {pv : Value} {md : List (String × Nat)}
    (hs : ((Valuation.entry (c k) n M f).lastWith false l S qb).1.stmt lbl pc =
      some ⟨dst, .load vol t (.mk (.ptr sp) pv) al, md⟩)
    (hfn : P.entry fn.name = some fn := by rfl) :
    ∃ v, (SNode.load lbl pc p).eval ((Valuation.entry (c k) n M f).lastWith false l S qb).1 vs =
      .ok v ∧ v.defined = true ∧ ∀ ft, t = .fp ft → ∃ b, v = .bits ft.fmt.bitWidth b := by
  obtain ⟨-, hPr, -⟩ := Kernel.start_entry h hk hf M n hfn
  obtain ⟨-, hkeep⟩ := Kernel.Foot.walk_keeps hF hL hn hP h hk hf hM n hp hqb hx hd hfn
  refine hE.load_at hP (by rw [(Valuation.lastWith_k false _ l S qb).1]; exact hPr) hs
    fun e he hr cb hcb => ?_
  have hw : e.writes = false := by
    have := List.all_eq_true.1 hro e he
    simpa [hr] using this
  have hnw : ∀ e' ∈ F.bufs, e'.writes = true → Kernel.argBlock fn args e'.param ≠ some cb :=
    fun e' he' hw' hcb' => by
      have hee := List.inj_on_of_nodup_map hP.apart he' he (hcb'.trans hcb.symm)
      rw [hee, hw] at hw'
      cases hw'
  rw [hkeep cb hnw]
  exact Kernel.Foot.Keeps.read_block hP h hM he hr hw hcb

-- `Kernel.Foot.ElemAt.load_ro`'s form before the literal stride: the element thread `k`.
example {P : Program} {fn : Func}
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
    {vs : List (Except Fault Val)} {t : Ty} {sp : Nat} {al : Option Nat} {p : SVal}
    (hE : Kernel.Foot.ElemAt F fn args P.layout k
      ((Valuation.entry (c k) n M f).lastWith false l S qb).1 vs false t sp al p)
    {lbl pc : Nat} {dst : Option Nat} {vol : Bool} {pv : Value} {md : List (String × Nat)}
    (hs : ((Valuation.entry (c k) n M f).lastWith false l S qb).1.stmt lbl pc =
      some ⟨dst, .load vol t (.mk (.ptr sp) pv) al, md⟩)
    (hfn : P.entry fn.name = some fn := by rfl) :
    ∃ v, (SNode.load lbl pc p).eval ((Valuation.entry (c k) n M f).lastWith false l S qb).1 vs =
      .ok v ∧ v.defined = true ∧ ∀ ft, t = .fp ft → ∃ b, v = .bits ft.fmt.bitWidth b :=
  Kernel.Foot.ElemAt.load_ro hF hL hn hro hP h hk hf hM n hp hqb hx hd hE hs hfn

/-- **The effects of a path's block run when its stores' values encode**, for every footprint:
under the premises of `Kernel.Foot.walk_keeps`, if each store of the last block of
`(l, ds, S) :: qb` has a value the layout encodes at its store's type there (`hv`,
`Kernel.Foot.run_ptr`'s), the block's effects run from its entry valuation
(`Valuation.lastWith`) to some memory: `Kernel.Foot.run_ptr` at the pointers
`Kernel.Foot.acc_ptr` gives, on each written buffer's block of `m` but for its bytes
(`Grid.start_blocks`, `Kernel.Foot.Keeps` at `M`, `Kernel.Foot.walk_keeps` after the blocks
before). The premise left is `hv`, the stores' values. -/
theorem Kernel.Foot.walk_run {P : Program} {fn : Func}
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
    (hv : ∀ lbl pc v p,
      SEff.store lbl pc v p ∈ ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.effs →
      ∃ x, v.eval ((Valuation.entry (c k) n M f).lastWith false l S qb).1
          (vals ((Valuation.entry (c k) n M f).lastWith false l S qb).1
            ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.nodes) = .ok x ∧
        ∀ dst vol t pv sp pv' al md,
          ((Valuation.entry (c k) n M f).lastWith false l S qb).1.stmt lbl pc =
            some ⟨dst, .store vol (.mk t pv) (.mk (.ptr sp) pv') al, md⟩ →
          (P.layout.encode t x).isSome = true)
    (hfn : P.entry fn.name = some fn := by rfl) :
    ∃ me, SEff.run ((Valuation.entry (c k) n M f).lastWith false l S qb).1
      (vals ((Valuation.entry (c k) n M f).lastWith false l S qb).1
        ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.nodes)
      ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.effs = .ok me := by
  obtain ⟨-, hPr, -⟩ := Kernel.start_entry h hk hf M n hfn
  obtain ⟨hsh, -⟩ := Kernel.Foot.walk_keeps hF hL hn hP h hk hf hM n hp hqb hx hd hfn
  rw [SEff.run]
  exact Kernel.Foot.run_ptr hP (by rw [(Valuation.lastWith_k false _ l S qb).1]; exact hPr)
    (Kernel.Foot.acc_ptr hF hL hn hP h hk hf hM n hp hqb hx hd hfn) hv
    fun e he _ cb hcb x hx => by
      obtain ⟨bs, hb, -⟩ := hM.2 e he cb hcb x (Grid.start_blocks h hx)
      obtain ⟨bs', hb'⟩ := hsh cb _ hb
      exact ⟨bs', hb'⟩

/-- **`Kernel.pathStores` of two paths joined**: for every program, kernel, fuel, parameters `sc`,
summaries `pre` before and paths `xs`, `ys`, the check of `xs ++ ys` is the check of `xs` and that
of `ys` after `xs`'s summaries (latest first). -/
theorem Kernel.pathStores_append {P : Program} {fn : Func} {fuel : Nat} {sc : List Nat} :
    ∀ {pre : List Summary} {xs ys : List (Nat × List Cond × Summary)},
      Kernel.pathStores P fn fuel sc pre (xs ++ ys) =
        (Kernel.pathStores P fn fuel sc pre xs &&
          Kernel.pathStores P fn fuel sc ((xs.map (·.2.2)).reverse ++ pre) ys)
  | _, [], _ => by simp [Kernel.pathStores]
  | pre, (l, ds, S) :: xs, ys => by
    simp only [List.cons_append, Kernel.pathStores, List.map_cons, List.reverse_cons,
      List.append_assoc]
    rw [Kernel.pathStores_append]
    simp only [Bool.and_assoc, List.nil_append]

/-- **The stores of a path's prefix's last block store values `Kernel.defV` accepts**, for every
footprint `Kernel.footOf` gives, path `(l, ds, S) :: q` of its list, prefix `qb` of `q` and
valuation `V`: each `store` effect of the summary `V.lastWith` reaches is of a `store` statement
of `fn`, of some type `t`, and its value is defined at `t` (`Kernel.defV`: a word of `t`'s width,
a float of `t` or a zero constant) at fuel the path's length plus one, the footprint's scalars'
parameters and the prefix's summaries (latest first) (`Kernel.footOf_obls`). The premise `hv`
of `Kernel.Foot.walk_run` asks each such value's word and its encoding. -/
theorem Kernel.footOf_store_at {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot}
    (hF : Kernel.footOf P fn paths = some F) {l : Nat} {ds : List Cond} {S : Summary}
    {q : List (Nat × List Cond × Summary)} (hp : (l, ds, S) :: q ∈ paths)
    {qb : List (Nat × List Cond × Summary)} (hqb : qb <+: q) (contract : Bool) (V : Valuation) :
    ∀ lbl pc x p, SEff.store lbl pc x p ∈ (V.lastWith contract l S qb).2.2.effs →
      ∃ dst vol t pv o al md, fn.stmtAt lbl pc = some ⟨dst, .store vol (.mk t pv) o al, md⟩ ∧
        Kernel.defV P fn (((l, ds, S) :: q).length + 1) (F.scalars.map (·.param))
          (((l, ds, S) :: qb).map (·.2.2)).reverse t x = true := by
  intro lbl pc x p hs
  obtain ⟨-, hO⟩ := Kernel.footOf_obls hF hp
  generalize ((l, ds, S) :: q).length + 1 = fu at hO ⊢
  obtain ⟨rest, hr⟩ := hqb
  rw [← hr, ← List.cons_append, Kernel.pathStores_append, Bool.and_eq_true] at hO
  have hO := hO.1
  obtain ⟨pre, hpre⟩ := Valuation.lastWith_ctx contract V l ds S qb
  generalize hb : ((l, ds, S) :: qb).getLast (List.cons_ne_nil _ _) = b
  have hsplit := List.dropLast_append_getLast (List.cons_ne_nil (l, ds, S) qb)
  rw [hb] at hsplit
  rw [← hsplit, Kernel.pathStores_append, Bool.and_eq_true] at hO
  obtain ⟨li, dsi, Si⟩ := b
  have hO := hO.2
  simp only [Kernel.pathStores, Bool.and_true, List.all_eq_true, List.append_nil] at hO
  rw [← hsplit] at hpre ⊢
  simp only [List.map_append, List.map_cons, List.map_nil, List.reverse_append,
    List.reverse_cons, List.reverse_nil, List.nil_append, List.singleton_append,
    List.cons.injEq] at hpre ⊢
  rw [← hpre.1] at hs
  have hst := hO _ hs
  simp only at hst
  split at hst
  · exact ⟨_, _, _, _, _, _, _, by assumption, hst⟩
  · simp at hst

end MojoProof.Sym
