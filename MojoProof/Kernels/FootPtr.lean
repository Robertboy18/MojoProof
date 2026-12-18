import MojoProof.Kernels.FootMaps

/-!
# The pointer of each access of a footprint's path

For every footprint `Kernel.footOf` gives, each effect of a block a path reaches has its pointer,
with no premise on the value of any operand (docs/proofs/safe.md, "The theorem over a launch
family (plan)"):

* `Kernel.resolve_inl`: an operand that `Kernel.resolve` reads as a register of the path's start
  is a register; `Kernel.pathObls_append`: the check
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
* `Kernel.Foot.acc_ptrBelow`: under `Kernel.Foot.effAt_reach`'s premises, when the held integer
  loads below a node `J` of the last block of a path's prefix are words (`Kernel.IntLoadsBelow`),
  each effect of that block whose operands there are below `J` has its pointer
  (`Kernel.Foot.PtrAt`): the index's value is a word (`Kernel.indexKey_val`), the thread's cell
  below the count of the guard the path takes (`Kernel.indexKey_gidx`, `Kernel.Foot.Pre.taken_lt`),
  or a bounded index's word read with the held loads below its node (`Kernel.wordW_valBelow`), the
  base the buffer's pointer at offset 0 (`Kernel.Foot.Pre.base_val`), and the `getelementptr` the
  element's (`Kernel.Foot.Pre.gep_node`). `Kernel.Foot.acc_ptr`: so each effect of that block has
  its pointer, with the held loads of `Kernel.Foot.load_ints` (below).
* `Kernel.Foot.ElemAt.load`, `Kernel.Foot.ElemAt.load_at`: the `load` node through such a
  pointer of a read buffer is a defined value, a word for a float type (for the first, also for
  an integer type), at a memory with each read buffer's block of the caller's but for its bytes,
  those bytes over its extent data (`Mem.DataBytes`); the second at a memory with each read
  buffer's block the caller's itself. A buffer only read meets the second at a memory of
  `Kernel.Foot.Keeps` at the start (`Kernel.Foot.Keeps.read_block`); every read buffer, written
  too or not, meets the first there (`Kernel.Foot.Keeps.read_data`: `Kernel.Foot.Keeps` keeps a
  read buffer's bytes over its extent data when the start's are).
* `Kernel.Foot.run_ptr`: effects with their pointers run, at a memory with each written
  buffer's block of the caller's but for its bytes, when each store's value has an encoding at
  its type (`Kernel.Foot.Pre.store_at` at the stored size).
* `Kernel.Foot.PtrAt.blockAt`: an effect with its pointer is through its buffer's block
  (`Kernel.Foot.BlockAt`, the premise of `Kernel.Foot.run_keeps`). With
  `Kernel.Foot.walk_keeps` (the blocks of a path before a block keep each block but for its
  bytes and each block no written buffer names as it is): `Kernel.Foot.ElemAt.load_ro` (a
  footprint with no buffer both read and written: each load of a buffer along a path is
  defined) and `Kernel.Foot.walk_run` (a path's block's effects run when its stores' values
  encode). `Kernel.pathStores_append`: the store check of two paths
  joined; `Kernel.footOf_store_at`: each store of that block is a `store` statement's, its value
  one `Kernel.defV` accepts.
* `Kernel.Foot.load_valBelow`, `Kernel.Foot.loadAfter_valBelow`: for every footprint, its buffers
  read, written or both, each load through a buffer's element along a path whose operands are
  below a node `J` is defined (a word for a float or an integer type) when the blocks before it
  keep data bytes (`Kernel.Foot.KeepsData`) and the held integer loads below `J` are words;
  `Kernel.Foot.load_ints`: hence they are words at every node, by induction on the path's
  prefixes and the node position (`Kernel.IntLoads`); `Kernel.Foot.load_val`,
  `Kernel.Foot.loadAfter_val`, `Kernel.Foot.load_words`: so each such load is defined;
  `Kernel.Foot.store_vals`: each store's value along a path is defined, and encodes at its type
  to data bytes (`Kernel.encode_word_data`, `Kernel.encodeAll_data`, `Kernel.zero_data`);
  `Kernel.Foot.keepsData_at`, `Kernel.Foot.walk_keepsData`: so each block of the path keeps data
  bytes, by induction on the path's prefixes.

For every footprint and every start of a launch of its launch test. Instances:
`MojoProofTest.VaddBlocks.vadd_ptr21`, `vadd_loads21` (`Kernel.Foot.load_words`) and
`vadd_run21` (`Kernel.Foot.walk_run`), at vector_addition's block 21,
`MojoProofTest.FootVals.vadd_obl21` (`Kernel.footOf_obl_at`), and
`MojoProofTest.VaddBlocks.vadd_entry_holds` (`Kernel.Foot.bool_holds`, at its entry block), and
`MojoProofTest.FootVals.vadd_ok21` (`Kernel.Foot.ok_holds`, at its block 21), and
`MojoProofTest.FootVals.vadd_store21` (`Kernel.footOf_store_at`, at its block 21).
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
fuel the path's length plus one, the footprint's scalars' and words' parameters with the
`noundef` integer ones (`Kernel.defArgs`), its buffers' parameters, the prefix's summaries (latest
first) and the
effects of the summary `V.lastWith` reaches
(`Kernel.footOf_obls`). -/
theorem Kernel.footOf_obl_at {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot}
    (hF : Kernel.footOf P fn paths = some F) {l : Nat} {ds : List Cond} {S : Summary}
    {q : List (Nat × List Cond × Summary)} (hp : (l, ds, S) :: q ∈ paths)
    {qb : List (Nat × List Cond × Summary)} (hqb : qb <+: q) (contract : Bool) (V : Valuation) :
    ∀ d ∈ (((l, ds, S) :: qb).getLast (List.cons_ne_nil _ _)).2.1,
      Kernel.oblOk P fn (((l, ds, S) :: q).length + 1)
        (F.scalars.map (·.param) ++ F.words.map (·.1) ++ Kernel.defArgs fn)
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
each register naming a scalar's parameter, a word's (`Kernel.Foot.words`) or a `noundef` integer
one (`Kernel.defArgs`) holds a word of the parameter's width (`Kernel.Foot.Pre.scalar_regs`,
`Kernel.footOf_scalar_ty`; `Kernel.Foot.Pre.words_regs`; `Kernel.Foot.Pre.defArgs_regs`); and the
blocks of
`(l, ds, S) :: qb` are ordered (`Kernel.pathObls_ordered`). -/
theorem Kernel.Foot.entry_words {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid}
    {c : Nat → Ctx} (hF : Kernel.footOf P fn paths = some F) (hP : F.Pre fn P.layout args m)
    (h : Grid.start P fn L args m ch oracle = .ok (g, c)) {k : Nat} (hk : k < g.threads.size)
    {f : Frame} (hf : (Grid.thread g k).frames = [f]) (M : Mem) (n : Nat) {l : Nat}
    {ds : List Cond} {S : Summary} {q : List (Nat × List Cond × Summary)}
    (hp : (l, ds, S) :: q ∈ paths) {qb : List (Nat × List Cond × Summary)} (hqb : qb <+: q)
    (hfn : P.entry fn.name = some fn := by mojo_entry) :
    k < volume L.grid * volume L.block ∧ (Valuation.entry (c k) n M f).ctx.prog = P ∧
      (Valuation.entry (c k) n M f).fn = fn ∧ (Valuation.entry (c k) n M f).ctx.env = L.env k ∧
      (∀ r q' w, Kernel.paramOf fn r = some q' →
        (F.scalars.map (·.param) ++ F.words.map (·.1) ++ Kernel.defArgs fn).contains q' = true →
        fn.params[q']?.map (·.ty) = some (.int w) →
        ∃ b : BitVec w, (Valuation.entry (c k) n M f).regs r = some (.bits w b)) ∧
      ∀ b ∈ (l, ds, S) :: qb, Kernel.ordered b.2.2 = true := by
  obtain ⟨hn, hPr, hfn', hE, -, hregs⟩ := Kernel.start_entry h hk hf M n hfn
  refine ⟨hn, hPr, hfn', hE, fun r q' w hq hc ht => ?_, ?_⟩
  · simp only [List.contains_append, Bool.or_eq_true, or_assoc] at hc
    rcases hc with hc | hc | hc
    rotate_left
    · obtain ⟨b, hb⟩ := Kernel.Foot.Pre.words_regs hP h hk hf hfn r q' w hq hc ht
      exact ⟨b, by rw [hregs]; exact hb⟩
    · obtain ⟨b, hb⟩ := Kernel.Foot.Pre.defArgs_regs hP h hk hf hfn r q' w hq hc ht
      exact ⟨b, by rw [hregs]; exact hb⟩
    obtain ⟨t, f', h1, h2, hr⟩ := Kernel.Foot.Pre.scalar_regs hF hP h hfn k hk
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

-- `Kernel.Foot.entry_words`' statement before the footprint's words (commit 86946cd7).
example {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid}
    {c : Nat → Ctx} (hF : Kernel.footOf P fn paths = some F) (hP : F.Pre fn P.layout args m)
    (h : Grid.start P fn L args m ch oracle = .ok (g, c)) {k : Nat} (hk : k < g.threads.size)
    {f : Frame} (hf : (Grid.thread g k).frames = [f]) (M : Mem) (n : Nat) {l : Nat}
    {ds : List Cond} {S : Summary} {q : List (Nat × List Cond × Summary)}
    (hp : (l, ds, S) :: q ∈ paths) {qb : List (Nat × List Cond × Summary)} (hqb : qb <+: q)
    (hfn : P.entry fn.name = some fn := by mojo_entry) :
    k < volume L.grid * volume L.block ∧ (Valuation.entry (c k) n M f).ctx.prog = P ∧
      (Valuation.entry (c k) n M f).fn = fn ∧ (Valuation.entry (c k) n M f).ctx.env = L.env k ∧
      (∀ r q' w, Kernel.paramOf fn r = some q' →
        (F.scalars.map (·.param) ++ Kernel.defArgs fn).contains q' = true →
        fn.params[q']?.map (·.ty) = some (.int w) →
        ∃ b : BitVec w, (Valuation.entry (c k) n M f).regs r = some (.bits w b)) ∧
      ∀ b ∈ (l, ds, S) :: qb, Kernel.ordered b.2.2 = true := by
  have ⟨h1, h2, h3, h4, h5, h6⟩ := Kernel.Foot.entry_words hF hP h hk hf M n hp hqb hfn
  refine ⟨h1, h2, h3, h4, fun r q' w hq hc => h5 r q' w hq ?_, h6⟩
  simp only [List.contains_append, Bool.or_eq_true, or_assoc] at hc ⊢
  exact hc.imp_right Or.inr

-- `Kernel.Foot.entry_words`' statement before the `noundef` integer parameters' words (commit
-- 470ba3fc).
example {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid}
    {c : Nat → Ctx} (hF : Kernel.footOf P fn paths = some F) (hP : F.Pre fn P.layout args m)
    (h : Grid.start P fn L args m ch oracle = .ok (g, c)) {k : Nat} (hk : k < g.threads.size)
    {f : Frame} (hf : (Grid.thread g k).frames = [f]) (M : Mem) (n : Nat) {l : Nat}
    {ds : List Cond} {S : Summary} {q : List (Nat × List Cond × Summary)}
    (hp : (l, ds, S) :: q ∈ paths) {qb : List (Nat × List Cond × Summary)} (hqb : qb <+: q)
    (hfn : P.entry fn.name = some fn := by mojo_entry) :
    k < volume L.grid * volume L.block ∧ (Valuation.entry (c k) n M f).ctx.prog = P ∧
      (Valuation.entry (c k) n M f).fn = fn ∧ (Valuation.entry (c k) n M f).ctx.env = L.env k ∧
      (∀ r q' w, Kernel.paramOf fn r = some q' → (F.scalars.map (·.param)).contains q' = true →
        fn.params[q']?.map (·.ty) = some (.int w) →
        ∃ b : BitVec w, (Valuation.entry (c k) n M f).regs r = some (.bits w b)) ∧
      ∀ b ∈ (l, ds, S) :: qb, Kernel.ordered b.2.2 = true := by
  have ⟨h1, h2, h3, h4, h5, h6⟩ := Kernel.Foot.entry_words hF hP h hk hf M n hp hqb hfn
  exact ⟨h1, h2, h3, h4, fun r q' w hq hc =>
    h5 r q' w hq (by simp only [List.contains_append, hc, Bool.true_or]), h6⟩

/-- **Each branch condition of a footprint's path's block is an `i1` word at every start**, for
every program `P`, kernel `fn` that is its entry of its name (`hfn`), list of paths, footprint `F`
that `Kernel.footOf P fn paths` gives, launch `L` of its launch test, arguments `args` and memory
`m` of its caller's side (`Kernel.Foot.Pre`), address choice and oracle whose start gives
`(g, c)`, thread `k` of `g` with frame `f`, memory `M`, step count `n`, path `(l, ds, S) :: q` of
the list and prefix `qb` of `q` whose blocks, `(l, ds, S)`'s and `qb`'s, have no `phi` exit
(`hx`): each condition `Cond.bool x` of the last block of `(l, ds, S) :: qb` is an `i1` word at
that block's entry valuation from thread `k`'s on `M` (`Valuation.lastWith`). The check reads
`x` by `Kernel.condDef` (`Kernel.footOf_obl_at`); `Kernel.condDef_val` gives the word at the
premises `Kernel.Foot.entry_words` gives, when the held integer loads of the path are words at
`M` (`hld`, `Kernel.IntLoads`; `Kernel.Foot.load_ints` gives it along a run whose blocks before
keep data): the only premise on `M`. -/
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
    (hld : Kernel.IntLoads fn (Valuation.entry (c k) n M f) l S qb)
    (hfn : P.entry fn.name = some fn := by mojo_entry) {x : SVal}
    (hd : Cond.bool x ∈ (((l, ds, S) :: qb).getLast (List.cons_ne_nil _ _)).2.1) :
    ∃ b, x.eval ((Valuation.entry (c k) n M f).lastWith false l S qb).1
      (vals ((Valuation.entry (c k) n M f).lastWith false l S qb).1
        ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.nodes) = .ok (.bits 1 b) := by
  have hok := Kernel.footOf_obl_at hF hp hqb false (Valuation.entry (c k) n M f) _ hd
  simp only [Kernel.oblOk] at hok
  obtain ⟨hn, hPr, hfn', hE, hsc, ho⟩ := Kernel.Foot.entry_words hF hP h hk hf M n hp hqb hfn
  exact Kernel.condDef_val hF hL hn hsc hPr hfn' hE hx ho hld hok

/-- **Each operand obligation of a footprint's path's block has a value at every start, or is a
node `Kernel.total` or `Kernel.gepOk` accepts**, under `Kernel.Foot.bool_holds`'s premises: for
each condition `Cond.ok x` of the last block of `(l, ds, S) :: qb`, either `x` evaluates without a
fault at that block's entry valuation from thread `k`'s on `M` (an integer constant, `null`, or
an operand `Kernel.wordR` reads, a constant it resolves to or a word `Kernel.wordWith` reads with
held integer loads, a word by `Kernel.wordR_val` at `Kernel.Foot.entry_words`' premises and
`hld`), or `x` is a node `Kernel.total` accepts at the check's fuel (the path's length plus one),
the scalars' and words' parameters with the `noundef` integer ones (`Kernel.defArgs`) and the
prefix's summaries, the latest first, or one `Kernel.gepOk` accepts there at the buffers'
parameters too (`Kernel.oblOk`'s last two cases, whose values are not proved here). -/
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
    (hld : Kernel.IntLoads fn (Valuation.entry (c k) n M f) l S qb)
    (hfn : P.entry fn.name = some fn := by mojo_entry) {x : SVal}
    (hd : Cond.ok x ∈ (((l, ds, S) :: qb).getLast (List.cons_ne_nil _ _)).2.1) :
    (∃ v, x.eval ((Valuation.entry (c k) n M f).lastWith false l S qb).1
      (vals ((Valuation.entry (c k) n M f).lastWith false l S qb).1
        ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.nodes) = .ok v) ∨
      Kernel.total P fn (((l, ds, S) :: q).length + 1)
        (F.scalars.map (·.param) ++ F.words.map (·.1) ++ Kernel.defArgs fn)
        (((l, ds, S) :: qb).map (·.2.2)).reverse x = true ∨
      Kernel.gepOk P fn (((l, ds, S) :: q).length + 1)
        (F.scalars.map (·.param) ++ F.words.map (·.1) ++ Kernel.defArgs fn)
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
    obtain ⟨b, hb⟩ := Kernel.wordR_val hF hL hn hsc hPr hfn' hE 64 hx ho hld hw
    exact ⟨_, hb⟩
  · exact .inr (.inl ht)
  · exact .inr (.inr hg)

section

variable {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid}
    {c : Nat → Ctx} (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hP : F.Pre fn P.layout args m)
    (h : Grid.start P fn L args m ch oracle = .ok (g, c)) {k : Nat} (hk : k < g.threads.size)
    {f : Frame} (hf : (Grid.thread g k).frames = [f]) (M : Mem) (n : Nat) {l : Nat}
    {ds : List Cond} {S : Summary} {q : List (Nat × List Cond × Summary)}
    (hp : (l, ds, S) :: q ∈ paths) {qb : List (Nat × List Cond × Summary)} (hqb : qb <+: q)
    (hx : ∀ b ∈ (l, ds, S) :: qb, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (hS : Kernel.intLoadFree fn S = true)
    (hqs : qb.all (fun b => Kernel.intLoadFree fn b.2.2) = true)
    (hfn : P.entry fn.name = some fn)

include hF hL hP h hk hf hp hqb hx hS hqs hfn

/-- **`Kernel.Foot.bool_holds` at a path with no integer load**, for every footprint, launch,
arguments, memory and thread of `Kernel.Foot.bool_holds`'s premises but `Kernel.IntLoads`, at a
path none of whose blocks loads an integer (`hS`, `hqs`: `Kernel.intLoadFree`; its held integer
loads are then words by `Kernel.IntLoads.of_free`): each `Cond.bool` condition of the prefix's
last block is an `i1` word at its entry valuation on `M`. The form for a caller without integer
loads. -/
theorem Kernel.Foot.bool_holds_free {x : SVal}
    (hd : Cond.bool x ∈ (((l, ds, S) :: qb).getLast (List.cons_ne_nil _ _)).2.1) :
    ∃ b, x.eval ((Valuation.entry (c k) n M f).lastWith false l S qb).1
      (vals ((Valuation.entry (c k) n M f).lastWith false l S qb).1
        ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.nodes) = .ok (.bits 1 b) :=
  Kernel.Foot.bool_holds hF hL hP h hk hf M n hp hqb hx (Kernel.IntLoads.of_free hS hqs) hfn hd

/-- **`Kernel.Foot.ok_holds` at a path with no integer load**, for every footprint, launch,
arguments, memory and thread of `Kernel.Foot.ok_holds`'s premises but `Kernel.IntLoads`, at a
path none of whose blocks loads an integer (`hS`, `hqs`: `Kernel.intLoadFree`; its held integer
loads are then words by `Kernel.IntLoads.of_free`): each `Cond.ok` operand of the prefix's last
block has a value at its entry valuation on `M`, or `Kernel.total` or `Kernel.gepOk` accepts it.
The form for a caller without integer loads. -/
theorem Kernel.Foot.ok_holds_free {x : SVal}
    (hd : Cond.ok x ∈ (((l, ds, S) :: qb).getLast (List.cons_ne_nil _ _)).2.1) :
    (∃ v, x.eval ((Valuation.entry (c k) n M f).lastWith false l S qb).1
      (vals ((Valuation.entry (c k) n M f).lastWith false l S qb).1
        ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.nodes) = .ok v) ∨
      Kernel.total P fn (((l, ds, S) :: q).length + 1)
        (F.scalars.map (·.param) ++ F.words.map (·.1) ++ Kernel.defArgs fn)
        (((l, ds, S) :: qb).map (·.2.2)).reverse x = true ∨
      Kernel.gepOk P fn (((l, ds, S) :: q).length + 1)
        (F.scalars.map (·.param) ++ F.words.map (·.1) ++ Kernel.defArgs fn)
        (F.bufs.map (·.param)) (((l, ds, S) :: qb).map (·.2.2)).reverse x = true :=
  Kernel.Foot.ok_holds hF hL hP h hk hf M n hp hqb hx (Kernel.IntLoads.of_free hS hqs) hfn hd

end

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
a block no buffer's argument names, `t` a struct, or some element `j` of a read buffer
(`Kernel.Foot.ElemAt` at `j`: thread `k`'s, or a read at a bounded index's or at `k`'s partner
cell, `Kernel.accOf`), `k` itself when every buffer's extent is a guard's (`Kernel.guardExt`), no
buffer has a partner (`Kernel.FootBuf`'s field `xor`) and no read-only buffer's extent is one
element (`Kernel.unitExt`: every thread may read a read-only buffer at its base, the element 0);
a `store` is of a `store`
statement of some type, space and alignment, through some element `j` of a written buffer
(thread `k`'s or its partner cell's), `k` itself under the same condition; an `alloca` or a
lifetime marker has none.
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
        ∃ j, (F.bufs.all (fun e => Kernel.guardExt e.extent && e.xor.isNone &&
          (e.writes || !Kernel.unitExt e.extent)) = true → j = k) ∧
          Kernel.Foot.ElemAt F fn args l j V vs false t sp al p)
  | .store lbl pc _ p => ∃ (dst : Option Nat) (vol : Bool) (t : Ty) (pv : Value) (sp : Nat)
      (pv' : Value) (al : Option Nat) (md : List (String × Nat)),
      V.stmt lbl pc = some ⟨dst, .store vol (.mk t pv) (.mk (.ptr sp) pv') al, md⟩ ∧
      ∃ j, (F.bufs.all (fun e => Kernel.guardExt e.extent && e.xor.isNone &&
          (e.writes || !Kernel.unitExt e.extent)) = true → j = k) ∧
        Kernel.Foot.ElemAt F fn args l j V vs true t sp al p
  | .alloca .. | .live .. => False

/-- **An effect with its pointer is through its buffer's block**, for footprint `F`, kernel
`fn`, arguments `args`, layout `l`, thread `k`, valuation `V`, node values `vs` and effect `x`:
`Kernel.Foot.PtrAt` gives `Kernel.Foot.BlockAt` (thread `k`'s element is in its buffer's block at
`k` times the stored size). -/
theorem Kernel.Foot.PtrAt.blockAt {F : Kernel.Foot} {fn : Func} {args : List Val} {l : Layout}
    {k : Nat} {V : Valuation} {vs : List (Except Fault Val)} {x : SEff}
    (h : Kernel.Foot.PtrAt F fn args l k V vs x) : Kernel.Foot.BlockAt F fn args l V vs x := by
  cases x with
  | load lbl pc p =>
    obtain ⟨dst, vol, t, sp, pv, al, md, hs, ⟨-, -, -, -, -, hfs⟩ |
      ⟨j, -, e, he, cb, -, -, hr, hcb, -, -, -, -, -, -, -, -, -, hpe⟩⟩ := h
    · exact ⟨dst, vol, t, sp, pv, al, md, hs, .inl hfs⟩
    · refine ⟨dst, vol, t, sp, pv, al, md, hs, .inr ⟨e, he, cb, hr, hcb, fun r hr' => ?_⟩⟩
      rw [hpe] at hr'
      cases hr'
      exact ⟨rfl, j, by push_cast; rfl⟩
  | store lbl pc v p =>
    obtain ⟨dst, vol, t, pv, sp, pv', al, md, hs, j, -, e, he, cb, -, -, hr, hcb, -, -, -, -, -, -,
      -, -, -, hpe⟩ := h
    refine ⟨dst, vol, t, pv, sp, pv', al, md, hs, e, he, cb, hr, hcb, fun r hr' => ?_⟩
    rw [hpe] at hr'
    cases hr'
    exact ⟨rfl, j, by push_cast; rfl⟩
  | alloca => exact h.elim
  | live => exact h.elim

/-- **Each access of a footprint's path has its pointer, given the held integer loads below a
node**, for every footprint: for every program `P`, kernel `fn` that is its entry of its name
(`hfn`, an auto-param), list of paths and footprint `F` that `Kernel.footOf P fn paths` gives,
launch `L` of `F`'s launch test, paths without `alloca`'s (`noAlloca`), arguments `args` and
memory `m` of `F.Pre`, start `(g, c)`, thread `k` of `g` with frame `f`, memory `M` of
`Kernel.Foot.Keeps` at `(· = k)`, step count `n`, path `(l, ds, S) :: q` of the list and prefix
`qb` of `q` whose blocks, with `(l, ds, S)`, exit without `phi`s and whose exits go to the next
block from thread `k`'s entry valuation on `M` (`hd`; a walk's, `WalkWith.dests`, the last
block's conditions not asked), and node position `J` below which the held integer loads of the
path are words (`hld`, `Kernel.IntLoadsBelow`; `Kernel.Foot.load_ints` gives it at the last
block's node count): each effect of the last block of `(l, ds, S) :: qb` (`Valuation.lastWith`)
each of whose operands that is a node of that block is below `J` has its pointer there
(`Kernel.Foot.PtrAt`, layout `P.layout`, element thread `k`'s cell `Kernel.cellOf`), with no
premise on any operand's value. A `load` of a `byval` copy is of a struct
(`Kernel.copyLoad_struct`) through the copy's register, a pointer at offset 0 to a block no buffer's
argument names (`Kernel.Foot.Pre.start_bufs`; the proof's `Grid.start_arg` gives thread `k`'s copy,
which `Kernel.Foot.PtrAt` does not keep). An access of a buffer (`Kernel.accOf`) is through a
one-index `getelementptr` node (`Kernel.nodeOf_valSelf`: of the last block, it is the access's
operand, so below `J`; each block is ordered, `Kernel.pathObls_ordered`) whose index is a word
(`Kernel.indexKey_val`) with the global index's key, so the guard the path takes bounds the
thread's cell by the count (`Kernel.indexKey_gidx`, `Kernel.guardParts_bits`,
`Kernel.guardsTo_hg`, `Kernel.Foot.Pre.bits_lt`) and the word is the thread's cell (below
`Kernel.countBound`), or, at a read-only access through a bounded index, a 64-bit word read with
the `noundef` integer parameters and the held integer loads below the `getelementptr`'s node
(`Kernel.wordW_valBelow`, its operands below it, `Kernel.ordered_lt`; `hld` at the node's prefix,
`Kernel.IntLoadsBelow.prefix`) below the index's bound (`Kernel.idxUb_holds_maps`), or, at an
access at a partner cell, a defined word (`Kernel.wordW_val` at the partner's scalar) that is the
partner cell below the count (`Kernel.xorCnt_cell`); its base is the buffer's pointer at offset 0
(`Kernel.Foot.Pre.base_val`), so the node is the cell's number of elements into the buffer's block
(`Kernel.Foot.Pre.gep_node`; `F.Pre`'s `nowrap` keeps the offset below `2 ^ 63`), at a buffer of `F`
that covers the access (`Kernel.addBuf_fold`). The premises that carry the weight are `hF` (the
accesses and the guards), `hP`, `hM`, `hd` (the guard taken) and `hld` (a bounded index's
loads). -/
theorem Kernel.Foot.acc_ptrBelow {P : Program} {fn : Func}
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
    {J : Nat} (hld : Kernel.IntLoadsBelow fn (Valuation.entry (c k) n M f) l S qb J)
    (hfn : P.entry fn.name = some fn := by mojo_entry) :
    ∀ x ∈ ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.effs,
      (∀ i, SVal.node i ∈ x.opnds →
        i < ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.nodes.length → i < J) →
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
  intro x hxb hxJ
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
  obtain ⟨o, hacc0⟩ := Kernel.pathAccs_effAcc hap' x hxb
  obtain ⟨-, hfnb, -⟩ := Valuation.lastWith_k false (Valuation.entry (c k) n M f) l S qb
  have hfnb' : ((Valuation.entry (c k) n M f).lastWith false l S qb).1.fn = fn := hfnb.trans hfnV
  -- the pointer of an access `footOf` reads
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
      (∀ i, p = SVal.node i →
        i < ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.nodes.length → i < J) →
      ∃ j, (F.bufs.all (fun e => Kernel.guardExt e.extent && e.xor.isNone &&
          (e.writes || !Kernel.unitExt e.extent)) = true →
          j = Kernel.cellOf fn L k) ∧ Kernel.Foot.ElemAt F fn args P.layout j
        ((Valuation.entry (c k) n M f).lastWith false l S qb).1
        (vals ((Valuation.entry (c k) n M f).lastWith false l S qb).1
          ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.nodes) st t sp al p := by
    intro e₀ s st inv t sp al p hacc ha hpJ
    have hmem : (e₀, s) ∈ accs.flatten :=
      List.mem_flatten.2 ⟨ap, hapm, Kernel.pathAccs_at hap' rfl hjx hacc⟩
    have hsF : ∀ s', s = some s' → s' ∈ F.scalars := by
      rintro s' rfl
      rw [h3, List.mem_append, List.mem_append, List.mem_eraseDups, List.mem_filterMap]
      exact Or.inl (Or.inl ⟨_, hmem, rfl⟩)
    obtain ⟨e, heF, hce⟩ := hcov _ hmem
    obtain ⟨hcp, hcx, hca, hcs, hcw, -, hcr, hcxo⟩ := hce
    rcases ha with ha | ⟨rfl, hb, hbx⟩
    swap
    · -- an access at the buffer's base: its element 0, at the launch's one thread if written
      obtain ⟨a, i, hal', hsp, -, hpos, hdt, hmod, hbp, rfl⟩ := Kernel.baseAcc_some hb
      obtain ⟨cb, hcb, -, -⟩ := hP.bufs e heF
      have hcb₀ : Kernel.argBlock fn args i = some cb := by rw [hcp] at hcb; exact hcb
      rw [hctx] at hbp
      have hbase := Kernel.Foot.Pre.base_val hP h hk hf (hM.1 k rfl) n hx ho hbp hcb₀
        (Kernel.Foot.Pre.block_ne hP heF hcb) hS (hal hqb)
        (Kernel.Foot.Keeps.space hP h hM heF hcb) hfn
      refine ⟨0, fun hall => ?_, e, heF, cb, a, .const 1, ?_, hcb, hcs, hsp,
        hal', hca, hpos, Nat.dvd_of_mod_eq_zero hmod, hdt, hcx, by simp [Kernel.Extent.eval],
        by simpa using hbase⟩
      · -- a written buffer: the launch's one thread; a read-only one fails the clause's premise
        have hge := List.all_eq_true.1 hall e heF
        cases hwe : e.writes
        · rw [hwe, hcx] at hge
          simp [Kernel.unitExt] at hge
        · have hk' := hk
          rw [Grid.start_size h,
            hone heF hwe (by rw [hcx]; rfl) (by rw [hcp]; exact Kernel.pathBase_at hxb hbx)] at hk'
          have hk0 : k = 0 := by omega
          subst hk0
          simp [Kernel.cellOf]
      cases st
      · exact hcr rfl
      · exact hcw rfl
    obtain ⟨a, ctx₁, glbl, gpc, base, idx, res, fl, src, pv, ix, md, cnt, hal', hsp, h64,
      hnd, hst, hpos, hsz, hmod, hbp, hro, hext, hesp, hea, -, hdt⟩ := Kernel.accOf_some ha
    rw [hctx] at hnd
    obtain ⟨qs₁, j₁, hq₁, hc₁, hj₁, hs₁, hv₁⟩ :=
      Kernel.nodeOf_valSelf (V := Valuation.entry (c k) n M f) hx ho hnd
    subst hc₁
    obtain ⟨hx₁, ho₁⟩ := Kernel.prefix_blocks hx ho hq₁
    have hq₁q : qs₁ <+: q := hq₁.trans hqb
    obtain ⟨hk₁, hfn₁, -⟩ := Valuation.lastWith_k false (Valuation.entry (c k) n M f) l S qs₁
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
    obtain ⟨ni, hxi, hlt, hni, hrw⟩ : ∃ ni,
        idx.eval ((Valuation.entry (c k) n M f).lastWith false l S qs₁).1
          (vals ((Valuation.entry (c k) n M f).lastWith false l S qs₁).1
            ((Valuation.entry (c k) n M f).lastWith false l S qs₁).2.2.nodes) =
          .ok (.bits 64 (BitVec.ofNat 64 ni)) ∧ ni < cnt.eval args ∧
        (F.bufs.all (fun e => Kernel.guardExt e.extent && e.xor.isNone &&
          (e.writes || !Kernel.unitExt e.extent)) = true →
          ni = Kernel.cellOf fn L k) ∧
        (if st then e₀.writes else e₀.reads) = true := by
      rcases hro with ⟨kk, tw, hik, hfs, hwr, hrd, -⟩ | ⟨B, hwW, hB, rfl, rfl, rfl, -, hrd⟩ |
        ⟨xq, sc, hxc, hwq, rfl, hwr, hrd, hxo⟩ | ⟨kk, qp, w₀, hik, -, hfp, rfl, rfl, hwr, hrd, -⟩
      · obtain ⟨bw, hib, hbeq⟩ := Kernel.indexKey_val (V := Valuation.entry (c k) n M f) hF hL hkn
          hx₁ ho₁ hik hPr hfnV hE
        obtain ⟨ps₂, yg, hp₂, hyg, hky⟩ := Kernel.indexKey_gidx hx₁ hik hib
        obtain ⟨⟨g1, g2, g3⟩, hgd, hgc⟩ := List.exists_of_findSome?_eq_some hfs
        obtain ⟨qs, hqs, hcq, w₀, b₀, hv, hl⟩ :=
          Kernel.guardParts_bits hx (Kernel.guardsTo_hg hd hsplit) _ hgd
        dsimp only at hcq hv hl
        subst hcq
        obtain ⟨hlt, hct⟩ := Kernel.Foot.Pre.bits_lt (i := Kernel.cellOf fn L k) hF hP hx hqs
          (hp₂.trans hq₁) hky (fun _ hu => Kernel.isGidxAny_eval hF hL hkn
            (Kernel.noPhi_prefix hx (hp₂.trans hq₁)) hyg hPr hfnV hE hu)
          hgc hv hl hsF hrs
        have htw : ∀ t, tw = some t → Kernel.cellOf fn L k < 2 ^ (t - 1) := fun t ht =>
          lt_of_lt_of_le hlt (hct t ht)
        refine ⟨_, by rw [hib, hbeq htw], hlt, fun _ => rfl, ?_⟩
        cases st
        · exact hrd
        · exact hwr
      · -- a bounded index: a word read with the held loads below the `getelementptr`'s node
        obtain ⟨bx, hbx⟩ := Kernel.wordW_valBelow hF hL hkn (sc := Kernel.defArgs fn)
          (Kernel.Foot.Pre.defArgs_regs hP h hk hf hfn) hPr hfnV hE 64 (J := j₁) hx₁ ho₁
          (fun _ => hld.prefix hq₁ fun e => Nat.le_of_lt (hpJ j₁ (hs₁ e)
            (by rw [← e]; exact (List.getElem?_eq_some_iff.1 hj₁).1)))
          (fun i hi _ => Kernel.ordered_lt (Kernel.ordered_last false _ ho₁) hj₁
            (by subst hi; simp [SNode.opnds])) hwW
        obtain ⟨hok, hcnt⟩ := Kernel.idxCnt_eval (B := B) (args := args)
          (lt_trans hc63 (by norm_num))
        have hH := Kernel.idxUb_holds_maps hx hPr hfnV (Kernel.Foot.Pre.int_regs hP h hk hf hfn)
          (Kernel.guardsTo_hg hd hsplit)
          (Kernel.Foot.load_maps hF hn hP h hk hf hM n hp hqb hx (Kernel.footOf_maps_ro hF) fuel
            hfn)
          64 hq₁ hB hok hbx
        refine ⟨bx.toNat, by rw [hbx]; simp, ?_, ?_, hrd⟩
        · rw [hcnt]
          exact Nat.lt_succ_of_le (hH 64 bx rfl).2.1
        · intro hall
          have hge := List.all_eq_true.1 hall e heF
          rw [hex, Kernel.guardExt_idxCnt, Bool.false_and] at hge
          cases hge
      · -- an access at the thread's partner cell: the index's value by its width at the scalar
        obtain ⟨s₀, hs₀, hsq⟩ := Kernel.footOf_xor_scalar hF e heF xq (hcxo.trans hxo)
        obtain ⟨bx, hbx⟩ := Kernel.wordW_val hF hL hkn (sc := [xq])
          (fun r q' w hr hq' hty => by
            obtain rfl : q' = xq := by simp at hq'; omega
            obtain ⟨v, -, -, hv⟩ := hrs' s₀ hs₀
            rw [← hsq, Kernel.footOf_scalar_ty hF s₀ hs₀, Option.some.injEq, Ty.int.injEq] at hty
            subst hty
            exact ⟨v, hv r (by rw [hsq]; exact hr)⟩)
          hPr hfnV hE 64 hx₁ ho₁ (fun h => absurd h Bool.false_ne_true)
          hwq
        obtain ⟨hni, -, hlt⟩ := Kernel.xorCnt_cell hF hL hkn hx hq₁ hPr hfnV hE hrs'
          (Kernel.guardsTo_hg hd hsplit) hxc (hsF sc rfl) ⟨s₀, hs₀, hsq⟩ hbx
        refine ⟨_, by rw [hbx, hni], hlt, fun hall => ?_, ?_⟩
        · have hge := List.all_eq_true.1 hall e heF
          rw [hcxo, hxo] at hge
          simp at hge
        · cases st
          · exact hrd
          · exact hwr
      · -- an access at a product guard: the cell below the product (`Kernel.guardProd_taken_lt`)
        obtain ⟨bw, hib, hbeq⟩ := Kernel.indexKey_val (V := Valuation.entry (c k) n M f) hF hL hkn
          hx₁ ho₁ hik hPr hfnV hE
        obtain ⟨ps₂, yg, hp₂, hyg, hky⟩ := Kernel.indexKey_gidx hx₁ hik hib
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
        refine ⟨_, by rw [hib, hbeq fun t ht => by cases ht], hlt, fun _ => rfl, ?_⟩
        cases st
        · exact hrd
        · exact hwr
    -- the buffer's base and its shape
    have hcb₀ : Kernel.argBlock fn args e₀.param = some cb := by rw [← hcp]; exact hcb
    have hbase := Kernel.Foot.Pre.base_val hP h hk hf (hM.1 k rfl) n hx₁ ho₁ hbp hcb₀
      (Kernel.Foot.Pre.block_ne hP heF hcb) hS (hal hq₁q) (Kernel.Foot.Keeps.space hP h hM heF hcb)
      hfn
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
      (by rw [hcs, hesp]; exact hst) hxi hcb hbase hsh₁
    have hpv := hv₁ _ hg
    rw [hsz] at hpv
    refine ⟨ni, hni, e, heF, cb, a, cnt, ?_, hcb, hcs.trans hesp, hsp, hal', hca.trans hea, hpos,
      Nat.dvd_of_mod_eq_zero hmod, hdt, hcx.trans hext, hlt, hpv⟩
    cases st
    · exact hcr hrw
    · exact hcw hrw
  rcases o with _ | ⟨e₀, s⟩
  · -- a load of a `byval` copy
    obtain ⟨lbl, pc, p, r, i, qq, d, t, sp, o', al, md, rfl, hres, hq, hpq, hs, hl⟩ :=
      Kernel.effAcc_none (Kernel.effAt_none hacc0)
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
  · rcases Kernel.effAt_acc hacc0 with ⟨lbl, pc, p, d, t, sp, o', al, md, rfl, hs, ha⟩ |
      ⟨lbl, pc, v, p, d, t, tv, sp, o', al, md, rfl, hs, ha⟩
    · obtain ⟨j, hj, he⟩ := place hacc0 ha fun i hi hl => hxJ i (by simp [SEff.opnds, hi]) hl
      exact ⟨d, false, t, sp, o', al, md, Valuation.stmt_of_fn hfnb' hs, .inr ⟨j, hj, he⟩⟩
    · obtain ⟨j, hj, he⟩ := place hacc0 ha fun i hi hl => hxJ i (by simp [SEff.opnds, hi]) hl
      exact ⟨d, false, t, tv, sp, o', al, md, Valuation.stmt_of_fn hfnb' hs, j, hj, he⟩

/-- **The load of thread `k`'s element of a read buffer is defined**, for every footprint: for
every footprint `F`, kernel `fn`, program `P`, arguments `args` and memory `m` of `F.Pre` (layout
`P.layout`), thread `k`, valuation `V` of program `P` (`hPr`), node values `vs`, statement `pc`
of block `lbl` that loads a `t` through a pointer of space `sp` with alignment `al`, and operand
`p` that is thread `k`'s element of a read buffer (`Kernel.Foot.ElemAt`), if `V`'s memory has
each read buffer's block of `m` but for its bytes and those bytes over the buffer's extent are
data (`hM`, `Mem.DataBytes`): the node `SNode.load lbl pc p` is a defined value `v`
(`Val.defined`), for a float type `t = .fp ft` a word of `ft`'s width, for an integer type
`t = .int w` a word of width `w`. `Kernel.Foot.Pre.load_data` at the element size `l.stored t`,
`SNode.eval_load` (the alignment `some A` with `A` dividing the positive stored size is `A`
itself), `Kernel.load_fp_bits`, `Kernel.load_scalar_bits`. `hM`, the premise that carries the
weight, is two per read buffer: its block is `m`'s but for its bytes, and those bytes over its
extent are data. A buffer `F` only reads meets both at a memory of `Kernel.Foot.Keeps` at the
start (its bytes the start's, `m`'s, data by `F.Pre`'s field `data`; `Kernel.Foot.ElemAt.load_at`
on the blocks). A buffer both read and written meets them at a memory of `Kernel.Foot.Keeps`
(`Kernel.Foot.Keeps.read_data`) after blocks that keep data (`Kernel.Foot.KeepsData`), whatever
the stores wrote (`Kernel.Foot.load_val`). -/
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
      (∀ ft, t = .fp ft → ∃ b, v = .bits ft.fmt.bitWidth b) ∧
      ∀ w, t = .int w → ∃ b, v = .bits w b := by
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
  refine ⟨v, SNode.eval_load hs hp (by rw [hal]; exact hl) (by simp [hd]), hd, ?_, ?_⟩
  · rintro ft rfl
    exact Kernel.load_fp_bits hl hd
  · rintro w rfl
    exact Kernel.load_scalar_bits (fun _ => rfl) hl hd

-- `Kernel.Foot.ElemAt.load`'s form at ac3e8c89, without the clause for an integer type: it
-- follows.
example {F : Kernel.Foot} {fn : Func} {P : Program} {args : List Val}
    {m : Mem} (hP : F.Pre fn P.layout args m) {k : Nat} {V : Valuation}
    {vs : List (Except Fault Val)} {t : Ty} {sp : Nat} {al : Option Nat} {p : SVal}
    (hE : Kernel.Foot.ElemAt F fn args P.layout k V vs false t sp al p) (hPr : V.ctx.prog = P)
    {lbl pc : Nat} {dst : Option Nat} {vol : Bool} {pv : Value} {md : List (String × Nat)}
    (hs : V.stmt lbl pc = some ⟨dst, .load vol t (.mk (.ptr sp) pv) al, md⟩)
    (hM : ∀ e ∈ F.bufs, e.reads = true → ∀ c, Kernel.argBlock fn args e.param = some c →
      (∀ x, m.blocks c = some x → ∃ bs, V.mem.blocks c = some { x with bytes := bs }) ∧
        V.mem.DataBytes c (e.extent.eval args)) :
    ∃ v, (SNode.load lbl pc p).eval V vs = .ok v ∧ v.defined = true ∧
      ∀ ft, t = .fp ft → ∃ b, v = .bits ft.fmt.bitWidth b :=
  (hE.load hP hPr hs hM).imp fun _ h => ⟨h.1, h.2.1, h.2.2.1⟩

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
  (hE.load hP hPr hs fun e he hr c hc => by
    obtain ⟨c', hc', blk, hb, hdat⟩ := hP.data e he hr
    rw [hc, Option.some.injEq] at hc'
    subst hc'
    exact ⟨fun x hx => ⟨x.bytes, by rw [hM e he hr _ hc, hx]⟩,
      ⟨blk, by rw [hM e he hr _ hc]; exact hb, hdat⟩⟩).imp fun _ h => ⟨h.1, h.2.1, h.2.2.1⟩

/-- **A load of thread `k`'s element of a read buffer after effects of its block is defined**,
for every footprint: under the premises of `Kernel.Foot.ElemAt.load`, if the effects `es` run from
`V`'s memory to `m'` (`SEff.run`) and `m'` has each read buffer's block of `m` but for its bytes,
its extent's bytes data (`hM`), the node `SNode.loadAfter lbl pc p es` has a value, as
`Kernel.Foot.ElemAt.load` gives at `V` with memory `m'`: the pointer's value does not read the
memory. -/
theorem Kernel.Foot.ElemAt.loadAfter {F : Kernel.Foot} {fn : Func} {P : Program}
    {args : List Val} {m : Mem} (hP : F.Pre fn P.layout args m) {k : Nat} {V : Valuation}
    {vs : List (Except Fault Val)} {t : Ty} {sp : Nat} {al : Option Nat} {p : SVal}
    (hE : Kernel.Foot.ElemAt F fn args P.layout k V vs false t sp al p) (hPr : V.ctx.prog = P)
    {lbl pc : Nat} {dst : Option Nat} {vol : Bool} {pv : Value} {md : List (String × Nat)}
    (hs : V.stmt lbl pc = some ⟨dst, .load vol t (.mk (.ptr sp) pv) al, md⟩)
    {es : List SEff} {m' : Mem} (hr : SEff.run V vs es = .ok m')
    (hM : ∀ e ∈ F.bufs, e.reads = true → ∀ c, Kernel.argBlock fn args e.param = some c →
      (∀ x, m.blocks c = some x → ∃ bs, m'.blocks c = some { x with bytes := bs }) ∧
        m'.DataBytes c (e.extent.eval args)) :
    ∃ v, (SNode.loadAfter lbl pc p es).eval V vs = .ok v ∧ v.defined = true ∧
      (∀ ft, t = .fp ft → ∃ b, v = .bits ft.fmt.bitWidth b) ∧
      ∀ w, t = .int w → ∃ b, v = .bits w b := by
  have hp : ∀ V' : Valuation, (p.eval { V' with mem := m' } vs) = p.eval V' vs := by
    intro V'; cases p <;> rfl
  have hE' : Kernel.Foot.ElemAt F fn args P.layout k { V with mem := m' } vs false t sp al p := by
    obtain ⟨e, he, cb, A, cnt, h1, h2, h3, h4, h5, h6, h7, h8, h9, h10, h11, h12⟩ := hE
    exact ⟨e, he, cb, A, cnt, h1, h2, h3, h4, h5, h6, h7, h8, h9, h10, h11, by rw [hp]; exact h12⟩
  obtain ⟨v, hv, hd⟩ := hE'.load hP hPr hs hM
  refine ⟨v, ?_, hd⟩
  have key : (SNode.loadAfter lbl pc p es).eval V vs =
      (SNode.load lbl pc p).eval { V with mem := m' } vs := by
    simp only [SNode.eval, Valuation.stmt] at hs ⊢
    rw [hs]
    simp only [hp, hr, bind, Except.bind]
  rw [key]; exact hv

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
        rcases hp with ⟨r, b, -, hp, -⟩ |
          ⟨j, -, e, -, cb, -, -, -, -, -, -, -, -, -, -, -, -, -, hp⟩
        · exact ⟨_, hp⟩
        · exact ⟨_, hp⟩
      obtain ⟨M₁, h₁, hb⟩ : ∃ M₁, (SEff.load lbl pc p).apply V vs M = .ok M₁ ∧
          M₁.blocks = M.blocks := ⟨_, SEff.apply_load hs hq, rfl⟩
      exact SEff.foldlM_cons_ex h₁
        (ih' (M₁ := M₁) fun e he hw c hc y hy => by rw [hb]; exact hM e he hw c hc y hy)
    | store lbl pc v p =>
      obtain ⟨dst, vol, t, pv, sp, pv', al, md, hs, j, -, e, he, cb, A, q, hw, hcb, rfl, hsp, rfl,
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

-- `Kernel.Foot.run_keeps`'s 72abf8f7 form, at effects with their pointers
-- (`Kernel.Foot.PtrAt`); it now asks only `Kernel.Foot.BlockAt`.
example {F : Kernel.Foot} {fn : Func} {args : List Val} {l : Layout}
    {k : Nat} {V : Valuation} {vs : List (Except Fault Val)} :
    ∀ {es : List SEff}, (∀ x ∈ es, Kernel.Foot.PtrAt F fn args l k V vs x) →
      ∀ {M M' : Mem}, es.foldlM (SEff.apply V vs) M = .ok M' →
      (∀ b x, M.blocks b = some x → ∃ bs, M'.blocks b = some { x with bytes := bs }) ∧
      ∀ b, (∀ e ∈ F.bufs, e.writes = true → Kernel.argBlock fn args e.param ≠ some b) →
        M'.blocks b = M.blocks b := by
  intro es hE M M' h
  exact Kernel.Foot.run_keeps (fun x hx => (hE x hx).blockAt) h

-- `Kernel.Foot.walk_keeps`'s 72abf8f7 form, with the launch test `hL` and the exits'
-- destinations `hd` among its premises (the effects' pointers were read through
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
    (hfn : P.entry fn.name = some fn := by mojo_entry) :
    (∀ b x, M.blocks b = some x → ∃ bs,
        ((Valuation.entry (c k) n M f).lastWith false l S qb).1.mem.blocks b =
          some { x with bytes := bs }) ∧
      ∀ b, (∀ e ∈ F.bufs, e.writes = true → Kernel.argBlock fn args e.param ≠ some b) →
        ((Valuation.entry (c k) n M f).lastWith false l S qb).1.mem.blocks b = M.blocks b :=
  Kernel.Foot.walk_keeps hF hn hP h hk hf hM n hp hqb hx hfn

/-- **A buffer read keeps the caller's block but for its bytes, and its data**, for every
footprint, whether or not it writes the buffer: under the premises of
`Kernel.Foot.Keeps.read_block` but `hw`, the block of each buffer `e` that `F` reads is `m`'s in
`M` but for its bytes, and those bytes over `e`'s extent are data (`Mem.DataBytes`), not
`m`'s values: `F.Pre`'s field `data` gives `m`'s bytes there data, `Grid.start_blocks` puts the
block in the start's memory, and `Kernel.Foot.Keeps` keeps the block but for its bytes and,
since `F` reads `e`, the data of its extent. -/
theorem Kernel.Foot.Keeps.read_data {F : Kernel.Foot} {fn : Func} {P : Program} {L : Launch}
    {args : List Val} {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid}
    {c : Nat → Ctx} (hP : F.Pre fn P.layout args m)
    (h : Grid.start P fn L args m ch oracle = .ok (g, c)) {T : Nat → Prop} {M : Mem}
    (hM : Kernel.Foot.Keeps F fn args g.mem T M) {e : Kernel.FootBuf} (he : e ∈ F.bufs)
    (hr : e.reads = true) {cb : Nat} (hcb : Kernel.argBlock fn args e.param = some cb) :
    (∀ x, m.blocks cb = some x → ∃ bs, M.blocks cb = some { x with bytes := bs }) ∧
      M.DataBytes cb (e.extent.eval args) := by
  obtain ⟨c', hc', blk, hb, hdat⟩ := hP.data e he hr
  rw [hcb, Option.some.injEq] at hc'
  subst hc'
  obtain ⟨bs, hbs, -, hkd⟩ := hM.2 e he _ hcb blk (Grid.start_blocks h hb)
  refine ⟨fun x hx => ?_, hkd hr ⟨blk, Grid.start_blocks h hb, hdat⟩⟩
  obtain rfl : blk = x := Option.some.inj (hb.symm.trans hx)
  exact ⟨bs, hbs⟩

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
its loads are `Kernel.Foot.load_val`'s, at blocks before it that keep data. -/
theorem Kernel.Foot.ElemAt.load_ro {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid}
    {c : Nat → Ctx} (hF : Kernel.footOf P fn paths = some F)
    (hn : noAlloca paths = true) (hro : F.bufs.all (fun e => !(e.reads && e.writes)) = true)
    (hP : F.Pre fn P.layout args m)
    (h : Grid.start P fn L args m ch oracle = .ok (g, c)) {k : Nat} (hk : k < g.threads.size)
    {f : Frame} (hf : (Grid.thread g k).frames = [f]) {M : Mem}
    (hM : Kernel.Foot.Keeps F fn args g.mem (· = k) M) (n : Nat) {l : Nat} {ds : List Cond}
    {S : Summary} {q : List (Nat × List Cond × Summary)} (hp : (l, ds, S) :: q ∈ paths)
    {qb : List (Nat × List Cond × Summary)} (hqb : qb <+: q)
    (hx : ∀ b ∈ (l, ds, S) :: qb, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    {vs : List (Except Fault Val)} {t : Ty} {sp : Nat} {al : Option Nat} {p : SVal} {j : Nat}
    (hE : Kernel.Foot.ElemAt F fn args P.layout j
      ((Valuation.entry (c k) n M f).lastWith false l S qb).1 vs false t sp al p)
    {lbl pc : Nat} {dst : Option Nat} {vol : Bool} {pv : Value} {md : List (String × Nat)}
    (hs : ((Valuation.entry (c k) n M f).lastWith false l S qb).1.stmt lbl pc =
      some ⟨dst, .load vol t (.mk (.ptr sp) pv) al, md⟩)
    (hfn : P.entry fn.name = some fn := by mojo_entry) :
    ∃ v, (SNode.load lbl pc p).eval ((Valuation.entry (c k) n M f).lastWith false l S qb).1 vs =
      .ok v ∧ v.defined = true ∧ ∀ ft, t = .fp ft → ∃ b, v = .bits ft.fmt.bitWidth b := by
  obtain ⟨-, hPr, -⟩ := Kernel.start_entry h hk hf M n hfn
  obtain ⟨-, hkeep⟩ := Kernel.Foot.walk_keeps hF hn hP h hk hf hM n hp hqb hx hfn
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
set_option linter.unusedVariables false in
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
    (hfn : P.entry fn.name = some fn := by mojo_entry) :
    ∃ v, (SNode.load lbl pc p).eval ((Valuation.entry (c k) n M f).lastWith false l S qb).1 vs =
      .ok v ∧ v.defined = true ∧ ∀ ft, t = .fp ft → ∃ b, v = .bits ft.fmt.bitWidth b :=
  Kernel.Foot.ElemAt.load_ro hF hn hro hP h hk hf hM n hp hqb hx hE hs hfn

-- `Kernel.Foot.ElemAt.load_ro`'s 72abf8f7 form, with the launch test `hL` and the exits'
-- destinations `hd` among its premises (the blocks before kept the buffer's block by the
-- 72abf8f7 form of `Kernel.Foot.walk_keeps`, which asked both).
set_option linter.unusedVariables false in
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
    {vs : List (Except Fault Val)} {t : Ty} {sp : Nat} {al : Option Nat} {p : SVal} {j : Nat}
    (hE : Kernel.Foot.ElemAt F fn args P.layout j
      ((Valuation.entry (c k) n M f).lastWith false l S qb).1 vs false t sp al p)
    {lbl pc : Nat} {dst : Option Nat} {vol : Bool} {pv : Value} {md : List (String × Nat)}
    (hs : ((Valuation.entry (c k) n M f).lastWith false l S qb).1.stmt lbl pc =
      some ⟨dst, .load vol t (.mk (.ptr sp) pv) al, md⟩)
    (hfn : P.entry fn.name = some fn := by mojo_entry) :
    ∃ v, (SNode.load lbl pc p).eval ((Valuation.entry (c k) n M f).lastWith false l S qb).1 vs =
      .ok v ∧ v.defined = true ∧ ∀ ft, t = .fp ft → ∃ b, v = .bits ft.fmt.bitWidth b :=
  Kernel.Foot.ElemAt.load_ro hF hn hro hP h hk hf hM n hp hqb hx hE hs hfn

/-- **`Kernel.pathStoresIn` of two paths joined**: for every program, kernel, fuel, parameters
`sc`, float casts flag `cv`, floats `acc` and integers `ia` of the path's start, summaries `pre`
before and paths `xs`, `ys`, the check of `xs ++ ys` is the check of `xs` and that of `ys` after
`xs`'s summaries (latest first). -/
theorem Kernel.pathStoresIn_append {P : Program} {fn : Func} {fuel : Nat} {sc : List Nat}
    {cv : Bool} {acc : List (Nat × FloatTy)} {ia : List (Nat × Nat)} :
    ∀ {pre : List Summary} {xs ys : List (Nat × List Cond × Summary)},
      Kernel.pathStoresIn P fn fuel sc cv acc ia pre (xs ++ ys) =
        (Kernel.pathStoresIn P fn fuel sc cv acc ia pre xs &&
          Kernel.pathStoresIn P fn fuel sc cv acc ia ((xs.map (·.2.2)).reverse ++ pre) ys)
  | _, [], _ => by simp [Kernel.pathStoresIn]
  | pre, (l, ds, S) :: xs, ys => by
    simp only [List.cons_append, Kernel.pathStoresIn, List.map_cons, List.reverse_cons,
      List.append_assoc]
    rw [Kernel.pathStoresIn_append]
    simp only [Bool.and_assoc, List.nil_append]

/-- **`Kernel.pathStoresAt` of two paths joined**: `Kernel.pathStoresIn_append` with no integer of
the path's start. -/
theorem Kernel.pathStoresAt_append {P : Program} {fn : Func} {fuel : Nat} {sc : List Nat}
    {cv : Bool} {acc : List (Nat × FloatTy)} :
    ∀ {pre : List Summary} {xs ys : List (Nat × List Cond × Summary)},
      Kernel.pathStoresAt P fn fuel sc cv acc pre (xs ++ ys) =
        (Kernel.pathStoresAt P fn fuel sc cv acc pre xs &&
          Kernel.pathStoresAt P fn fuel sc cv acc ((xs.map (·.2.2)).reverse ++ pre) ys) :=
  Kernel.pathStoresIn_append

/-- **`Kernel.pathStores` of two paths joined**: `Kernel.pathStoresAt_append` with no float cast
read and no register of the path's start read as a float. -/
theorem Kernel.pathStores_append {P : Program} {fn : Func} {fuel : Nat} {sc : List Nat}
    {pre : List Summary} {xs ys : List (Nat × List Cond × Summary)} :
      Kernel.pathStores P fn fuel sc pre (xs ++ ys) =
        (Kernel.pathStores P fn fuel sc pre xs &&
          Kernel.pathStores P fn fuel sc ((xs.map (·.2.2)).reverse ++ pre) ys) :=
  Kernel.pathStoresAt_append

/-- **The stores of a path's prefix's last block store values `Kernel.defV` accepts**, for every
footprint `Kernel.footOf` gives, path `(l, ds, S) :: q` of its list, prefix `qb` of `q` and
valuation `V`: each `store` effect of the summary `V.lastWith` reaches is of a `store` statement
of `fn`, of some type `t`, and its value is defined at `t` (`Kernel.defV`: a word of `t`'s width,
a float of `t` or a zero constant) at fuel the path's length plus one, the footprint's scalars'
and words' parameters with the `noundef` integer ones (`Kernel.defArgs`) and the prefix's
summaries (latest first) (`Kernel.footOf_obls`). The premise `hv` of `Kernel.Foot.walk_run`
asks each such value's word and its encoding. -/
theorem Kernel.footOf_store_at {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot}
    (hF : Kernel.footOf P fn paths = some F) {l : Nat} {ds : List Cond} {S : Summary}
    {q : List (Nat × List Cond × Summary)} (hp : (l, ds, S) :: q ∈ paths)
    {qb : List (Nat × List Cond × Summary)} (hqb : qb <+: q) (contract : Bool) (V : Valuation) :
    ∀ lbl pc x p, SEff.store lbl pc x p ∈ (V.lastWith contract l S qb).2.2.effs →
      ∃ dst vol t pv o al md, fn.stmtAt lbl pc = some ⟨dst, .store vol (.mk t pv) o al, md⟩ ∧
        Kernel.defV P fn (((l, ds, S) :: q).length + 1)
          (F.scalars.map (·.param) ++ F.words.map (·.1) ++ Kernel.defArgs fn)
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
  simp only [Kernel.pathStores, Kernel.pathStoresAt, Kernel.pathStoresIn, Bool.and_true,
    List.all_eq_true, List.append_nil] at hO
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

/-- **A load of a footprint's path that is no struct's has a value, given the held integer
loads below a node**, for every footprint, its buffers read, written or both: under the premises
of `Kernel.Foot.acc_ptrBelow` (`hld`, the held integer loads below node `J` are words), if each
block before the last of `(l, ds, S) :: qb` keeps data at its entry valuation (`hkd`,
`Kernel.Foot.KeepsData`, which `Kernel.Foot.walk_keepsData` gives), for each `load` effect of the
last block whose operand, if a node of that block, is below `J` (`hJ`) and whose statement in `fn`
is not a load of a struct (`hns`), its node `SNode.load lbl pc p` has a value at that block's
entry valuation, for a load of a float type `.fp ft` a word of `ft`'s width, for a load of an
integer type `.int w` a word of width `w` (so a loaded word of a read buffer is no `poison` or
`undef`, at every memory of `Kernel.Foot.Keeps`, written buffers included).
`Kernel.Foot.acc_ptrBelow` gives the effect's pointer: not a copy's (`Kernel.Foot.PtrAt`'s
register case is of a struct), so an element of a read buffer, whose load
`Kernel.Foot.ElemAt.load` evaluates: the buffer's block is the caller's but for its bytes
(`Kernel.Foot.Keeps.read_data` at `M`, `Kernel.Foot.walk_keeps` after the blocks before), and
its bytes over its extent are data at `M` (`Kernel.Foot.Keeps.read_data`) and after each block
before (`Valuation.lastWith_data`), whatever the stores wrote. -/
theorem Kernel.Foot.load_valBelow {P : Program} {fn : Func}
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
    (hkd : ∀ qs y, qs ++ [y] <+: qb → Kernel.Foot.KeepsData
      ((Valuation.entry (c k) n M f).lastWith false l S qs).1
      ((Valuation.entry (c k) n M f).lastWith false l S qs).2.2)
    {J : Nat} (hld : Kernel.IntLoadsBelow fn (Valuation.entry (c k) n M f) l S qb J)
    {lbl pc : Nat} {p : SVal} (he : SEff.load lbl pc p ∈
        ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.effs)
    (hJ : ∀ i, SVal.node i ∈ (SNode.load lbl pc p).opnds →
      i < ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.nodes.length → i < J)
    (hns : (!(fn.stmtAt lbl pc matches some ⟨_, .load _ (.struct _) _ _, _⟩)) = true)
    (hfn : P.entry fn.name = some fn := by mojo_entry) :
    ∃ v, (SNode.load lbl pc p).eval ((Valuation.entry (c k) n M f).lastWith false l S qb).1
        (vals ((Valuation.entry (c k) n M f).lastWith false l S qb).1
        ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.nodes) = .ok v ∧
      (∀ dst vol ft o al md, fn.stmtAt lbl pc = some ⟨dst, .load vol (.fp ft) o al, md⟩ →
        ∃ b, v = .bits ft.fmt.bitWidth b) ∧
      ∀ dst vol w o al md, fn.stmtAt lbl pc = some ⟨dst, .load vol (.int w) o al, md⟩ →
        ∃ b, v = .bits w b := by
  obtain ⟨-, hPr, hfn', -⟩ := Kernel.start_entry h hk hf M n hfn
  have hfq : ((Valuation.entry (c k) n M f).lastWith false l S qb).1.fn = fn :=
      (Valuation.lastWith_k false _ l S qb).2.1.trans hfn'
  obtain ⟨dst, vol, t, sp, pv, al, md, hs, ⟨r, b, -, -, -, fs, rfl⟩ | ⟨j, -, hE⟩⟩ :=
    Kernel.Foot.acc_ptrBelow hF hL hn hP h hk hf hM n hp hqb hx hd hld hfn _ he hJ
  · rw [Valuation.stmt, hfq] at hs
    rw [hs] at hns
    simp at hns
  · obtain ⟨hsh, -⟩ := Kernel.Foot.walk_keeps hF hn hP h hk hf hM n hp hqb hx hfn
    obtain ⟨v, hv, -, hb, hi⟩ := hE.load hP
      (by rw [(Valuation.lastWith_k false _ l S qb).1]; exact hPr) hs fun e he hr cb hcb => by
        obtain ⟨hb, hD⟩ := hM.read_data hP h he hr hcb
        refine ⟨fun x hx => ?_,
          Valuation.lastWith_data (Valuation.entry (c k) n M f) l S qb hkd _ _ hD⟩
        obtain ⟨bs, hbs⟩ := hb x hx
        obtain ⟨bs', hbs'⟩ := hsh cb _ hbs
        exact ⟨bs', hbs'⟩
    refine ⟨v, hv, fun dst' vol' ft o' al' md' hs' => hb ft ?_,
      fun dst' vol' w o' al' md' hs' => hi w ?_⟩
    · rw [Valuation.stmt, hfq, hs'] at hs
      cases hs
      rfl
    · rw [Valuation.stmt, hfq, hs'] at hs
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

/-- **A held integer load after stores of loaded words is a word, given the held integer loads
below a node**, for every footprint: under the premises of `Kernel.Foot.load_valBelow` but `hJ`
(`hkd`, each block before the last keeps data; `hld`, the held integer loads below node `J` are
words), for each `load` effect of the last block of `(l, ds, S) :: qb` whose statement loads an
integer of width `w` and effects `es` that are the first of that block's effects (`hes`) and store
only loaded words (`Kernel.storesLoaded`), the operands of `SNode.loadAfter lbl pc p es` that are
nodes of that block below `J` (`hJ`), the node `SNode.loadAfter lbl pc p es` is a word of width
`w` at that block's entry valuation. Each store of `es` stores a held integer load's word at the
load's width (`Kernel.Foot.load_valBelow`, below `J` by `hJ`), which encodes
(`Kernel.Foot.run_ptr` runs `es`) as data bytes (`Kernel.encode_word_data`,
`Mem.store_dataBytes`; a `load` only logs,
`SEff.apply_load_blocks`), so after `es` each read buffer's block is the caller's but for its
bytes (`Kernel.Foot.run_keeps`) and its extent's bytes are data (`Kernel.Foot.foldlM_data`):
`Kernel.Foot.ElemAt.loadAfter` at the load's element (`Kernel.Foot.acc_ptrBelow`). It says that the
load reads some defined word of width `w`, not which one: not that it reads a word `es` stored (in
the `True` bitonic file the index loads after the key stores read the index buffer, another
block). -/
theorem Kernel.Foot.loadAfter_valBelow {P : Program} {fn : Func}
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
    (hkd : ∀ qs y, qs ++ [y] <+: qb → Kernel.Foot.KeepsData
      ((Valuation.entry (c k) n M f).lastWith false l S qs).1
      ((Valuation.entry (c k) n M f).lastWith false l S qs).2.2)
    {J : Nat} (hld : Kernel.IntLoadsBelow fn (Valuation.entry (c k) n M f) l S qb J)
    {lbl pc : Nat} {p : SVal} {es : List SEff} (he : SEff.load lbl pc p ∈
        ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.effs)
    (hes : es <+: ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.effs)
    (hsl : Kernel.storesLoaded fn ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2 es
      = true)
    {dst : Option Nat} {vol : Bool} {w : Nat} {o : TValue} {al : Option Nat}
    {md : List (String × Nat)} (hst : fn.stmtAt lbl pc = some ⟨dst, .load vol (.int w) o al, md⟩)
    (hJ : ∀ i, SVal.node i ∈ (SNode.loadAfter lbl pc p es).opnds →
      i < ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.nodes.length → i < J)
    (hfn : P.entry fn.name = some fn := by mojo_entry) :
    ∃ b : BitVec w, (SNode.loadAfter lbl pc p es).eval
        ((Valuation.entry (c k) n M f).lastWith false l S qb).1
        (vals ((Valuation.entry (c k) n M f).lastWith false l S qb).1
        ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.nodes) = .ok (.bits w b) := by
  obtain ⟨-, hPr, hfn', -⟩ := Kernel.start_entry h hk hf M n hfn
  obtain ⟨-, -, -, -, -, ho⟩ := Kernel.Foot.entry_words hF hP h hk hf M n hp hqb hfn
  have hS := Kernel.ordered_last false (Valuation.entry (c k) n M f) ho
  have hfq : ((Valuation.entry (c k) n M f).lastWith false l S qb).1.fn = fn :=
      (Valuation.lastWith_k false _ l S qb).2.1.trans hfn'
  have hPr' : ((Valuation.entry (c k) n M f).lastWith false l S qb).1.ctx.prog = P := by
    rw [(Valuation.lastWith_k false _ l S qb).1]; exact hPr
  have hA := Kernel.Foot.acc_ptrBelow hF hL hn hP h hk hf hM n hp hqb hx hd hld hfn
  have hAes : ∀ x ∈ es, _ := fun x hx => hA x (hes.subset hx) fun i hi hl =>
    hJ i (List.mem_cons_of_mem _ (List.mem_flatMap.2 ⟨x, hx, hi⟩)) hl
  obtain ⟨hsh, -⟩ := Kernel.Foot.walk_keeps hF hn hP h hk hf hM n hp hqb hx hfn
  -- each store of `es` stores a held integer load's word at the load's width
  have hv : ∀ lbl' pc' v p', SEff.store lbl' pc' v p' ∈ es →
      ∃ x, v.eval ((Valuation.entry (c k) n M f).lastWith false l S qb).1
        (vals ((Valuation.entry (c k) n M f).lastWith false l S qb).1
        ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.nodes) = .ok x ∧
      ∃ w' b', x = .bits w' b' ∧ ∀ dst vol t pv sp pv' al md,
        ((Valuation.entry (c k) n M f).lastWith false l S qb).1.stmt lbl' pc' =
          some ⟨dst, .store vol (.mk t pv) (.mk (.ptr sp) pv') al, md⟩ → t = .int w' := by
    intro lbl' pc' v p' hm
    have hsv := List.all_eq_true.1 hsl _ hm
    cases v with
    | node i =>
      simp only at hsv
      split at hsv
      · rename_i l' pc'' q' dst' vol' w1 pv1 o1 al1 md1 hni hsti
        rw [Bool.and_eq_true] at hsv
        obtain ⟨hc, hw⟩ := hsv
        split at hw
        · rename_i dst'' vol'' w2 o2 al2 md2 hsl'
          have hw21 : w2 = w1 := beq_iff_eq.1 hw
          subst hw21
          obtain ⟨v0, hv0, -, hb0⟩ := Kernel.Foot.load_valBelow hF hL hn hP h hk hf hM n hp hqb
            hx hd hkd hld (List.contains_iff_mem.1 hc)
            (fun i' hi' _ => lt_trans (Kernel.ordered_lt hS hni hi')
              (hJ i (List.mem_cons_of_mem _ (List.mem_flatMap.2 ⟨_, hm, by simp [SEff.opnds]⟩))
                (List.getElem?_eq_some_iff.1 hni).1))
            (by rw [hsl']; rfl) hfn
          obtain ⟨b0, rfl⟩ := hb0 _ _ _ _ _ _ hsl'
          refine ⟨_, ?_, w2, b0, rfl, fun dst vol t pv sp pv' al md hs => ?_⟩
          · simp only [SVal.eval, Kernel.vals_ordered hS hni, hv0]
            rfl
          · rw [Valuation.stmt, hfq, hsti] at hs
            cases hs
            rfl
        · exact absurd hw Bool.false_ne_true
      · exact absurd hsv Bool.false_ne_true
    | _ => simp at hsv
  obtain ⟨M', hM'⟩ := Kernel.Foot.run_ptr hP hPr' hAes
    (fun lbl' pc' v p' hm => by
      obtain ⟨x, hx, w', b', rfl, ht⟩ := hv lbl' pc' v p' hm
      refine ⟨_, hx, fun dst vol t pv sp pv' al md hs => ?_⟩
      rw [ht _ _ _ _ _ _ _ _ hs]
      simp [Layout.encode])
    fun e he _ cb hcb x hx => by
      obtain ⟨bs, hb, -⟩ := hM.2 e he cb hcb x (Grid.start_blocks h hx)
      obtain ⟨bs', hb'⟩ := hsh cb _ hb
      exact ⟨bs', hb'⟩
  obtain ⟨hkb, -⟩ := Kernel.Foot.run_keeps (fun x hx => (hAes x hx).blockAt) hM'
  have hdat := Kernel.Foot.foldlM_data (fun e' he' M₁ M₂ happ cb size hm => by
    have hpe := hAes e' he'
    cases e' with
    | load lbl' pc' p' =>
      unfold Mem.DataBytes at hm ⊢
      rw [SEff.apply_load_blocks happ]
      exact hm
    | store lbl' pc' v p' =>
      obtain ⟨dst, vol, t, pv, sp, pv', al, md, hs, -⟩ := hpe
      obtain ⟨x, hxv, w', b', rfl, ht⟩ := hv lbl' pc' v p' he'
      have htw := ht _ _ _ _ _ _ _ _ hs
      subst htw
      simp only [SEff.apply, hs] at happ
      obtain ⟨x', hx', happ⟩ := Except.bind_eq_ok.1 happ
      rw [hxv] at hx'
      cases hx'
      obtain ⟨_, -, happ⟩ := Except.bind_eq_ok.1 happ
      obtain ⟨_, -, happ⟩ := Except.bind_eq_ok.1 happ
      rw [hPr'] at happ
      exact Mem.store_dataBytes
        (fun bs hbs => Kernel.encode_word_data (.inl ⟨w', rfl⟩) ⟨_, _, rfl⟩ hbs) happ hm
    | alloca => exact (hpe : False).elim
    | live => exact (hpe : False).elim) hM'
  obtain ⟨dst₁, vol₁, t, sp, pv, al₁, md₁, hs, ⟨r, b, -, -, -, fs, rfl⟩ | ⟨j, -, hE⟩⟩ := hA _ he
    fun i hi hl => hJ i
      (by simp only [SEff.opnds, List.mem_singleton] at hi; simp [SNode.opnds, hi]) hl
  · rw [Valuation.stmt, hfq, hst] at hs
    cases hs
  · have hr : SEff.run ((Valuation.entry (c k) n M f).lastWith false l S qb).1
        (vals ((Valuation.entry (c k) n M f).lastWith false l S qb).1
        ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.nodes) es = .ok M' := by
      rw [SEff.run]; exact hM'
    obtain ⟨v, hv', -, -, hi⟩ := hE.loadAfter hP hPr' hs hr fun e he hr cb hcb => by
      obtain ⟨hb, hD⟩ := hM.read_data hP h he hr hcb
      refine ⟨fun x hx => ?_,
        hdat _ _ (Valuation.lastWith_data (Valuation.entry (c k) n M f) l S qb hkd _ _ hD)⟩
      obtain ⟨bs, hbs⟩ := hb x hx
      obtain ⟨bs', hbs'⟩ := hsh cb _ hbs
      obtain ⟨bs'', hbs''⟩ := hkb cb _ hbs'
      exact ⟨bs'', hbs''⟩
    rw [Valuation.stmt, hfq, hst] at hs
    cases hs
    obtain ⟨b, rfl⟩ := hi w rfl
    exact ⟨b, hv'⟩

/-- **The held integer loads of a footprint's path are words**, for every footprint: under the
premises of `Kernel.Foot.load_val` (`hkd`, each block before the last keeps data), for each prefix
`qs` of `qb` and `load` node `j` of the last block of `(l, ds, S) :: qs` whose load that block's
effects hold and whose statement loads an integer of width `w`, node `j`'s value in that block's
node values is a word of width `w` (`Kernel.IntLoads`, the premise of `Kernel.wordW_val`,
`Kernel.condAtom_val` and `Kernel.condDef_val`), any buffer the footprint reads and any width; and
so is such a load after the block's first effects when they store only loaded words
(`SNode.loadAfter`, `Kernel.storesLoaded`). By induction on the prefix and, at each prefix, on the
node position `J` (`Kernel.IntLoadsBelow`): the loads of the shorter prefixes are words by
induction, and the load at node `J` reads only nodes below `J` (`Kernel.ordered_lt`), so
`Kernel.Foot.load_valBelow` or `Kernel.Foot.loadAfter_valBelow` at `J` gives its word
(`Kernel.vals_ordered`): an access through a bounded index reads the held loads below its
`getelementptr`'s node (`Kernel.Foot.acc_ptrBelow`). -/
theorem Kernel.Foot.load_ints {P : Program} {fn : Func}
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
    (hkd : ∀ qs y, qs ++ [y] <+: qb → Kernel.Foot.KeepsData
      ((Valuation.entry (c k) n M f).lastWith false l S qs).1
      ((Valuation.entry (c k) n M f).lastWith false l S qs).2.2)
    (hfn : P.entry fn.name = some fn := by mojo_entry) :
    Kernel.IntLoads fn (Valuation.entry (c k) n M f) l S qb := by
  obtain ⟨-, -, -, -, -, ho⟩ := Kernel.Foot.entry_words hF hP h hk hf M n hp hqb hfn
  -- at a prefix whose shorter prefixes' loads are words, by induction on the node position
  have step : ∀ qs, qs <+: qb →
      (∀ qs', qs' <+: qs → qs' ≠ qs → Kernel.IntLoads fn (Valuation.entry (c k) n M f) l S qs') →
      ∀ J, Kernel.IntLoadsBelow fn (Valuation.entry (c k) n M f) l S qs J := by
    intro qs hqs hpre J
    obtain ⟨-, ho'⟩ := Kernel.prefix_blocks hx ho hqs
    have hS := Kernel.ordered_last false (Valuation.entry (c k) n M f) ho'
    obtain ⟨hqs', hx', hd'⟩ := Kernel.Foot.prefix_walk hqb hx hd hqs
    have hkd' := fun qs' y (h' : qs' ++ [y] <+: qs) => hkd qs' y (h'.trans hqs)
    induction J with
    | zero =>
      intro qs' hq'
      by_cases e : qs' = qs
      · exact ⟨fun _ _ _ _ hj => absurd (hj e) (Nat.not_lt_zero _),
          fun _ _ _ _ _ hj => absurd (hj e) (Nat.not_lt_zero _)⟩
      · obtain ⟨h1, h2⟩ := hpre qs' hq' e qs' (List.prefix_refl _)
        exact ⟨fun j lbl pc p _ hj =>
            h1 j lbl pc p (fun _ => (List.getElem?_eq_some_iff.1 hj).1) hj,
          fun j lbl pc p es _ hj =>
            h2 j lbl pc p es (fun _ => (List.getElem?_eq_some_iff.1 hj).1) hj⟩
    | succ J ih =>
      intro qs' hq'
      obtain ⟨h1, h2⟩ := ih qs' hq'
      have hlt : ∀ {j}, (qs' = qs → j < J + 1) → ¬(qs' = qs ∧ j = J) → qs' = qs → j < J :=
        fun hj hn e => lt_of_le_of_ne (Nat.lt_succ_iff.1 (hj e)) fun e' => hn ⟨e, e'⟩
      refine ⟨fun j lbl pc p hjJ hj he dst vol w o al md hst => ?_,
        fun j lbl pc p es hjJ hj he hes hsl dst vol w o al md hst => ?_⟩
      · by_cases e : qs' = qs ∧ j = J
        · obtain ⟨rfl, rfl⟩ := e
          obtain ⟨v, hv, -, hb⟩ := Kernel.Foot.load_valBelow hF hL hn hP h hk hf hM n hp hqs' hx'
            hd' hkd' ih he (fun i hi _ => Kernel.ordered_lt hS hj hi) (by rw [hst]; rfl) hfn
          obtain ⟨b, rfl⟩ := hb _ _ _ _ _ _ hst
          exact ⟨b, by rw [Kernel.vals_ordered hS hj, hv]⟩
        · exact h1 j lbl pc p (hlt hjJ e) hj he dst vol w o al md hst
      · by_cases e : qs' = qs ∧ j = J
        · obtain ⟨rfl, rfl⟩ := e
          obtain ⟨b, hb⟩ := Kernel.Foot.loadAfter_valBelow hF hL hn hP h hk hf hM n hp hqs' hx'
            hd' hkd' ih he hes hsl hst (fun i hi _ => Kernel.ordered_lt hS hj hi) hfn
          exact ⟨b, by rw [Kernel.vals_ordered hS hj, hb]⟩
        · exact h2 j lbl pc p es (hlt hjJ e) hj he hes hsl dst vol w o al md hst
  suffices H : ∀ qs, qs <+: qb → ∀ J,
      Kernel.IntLoadsBelow fn (Valuation.entry (c k) n M f) l S qs J from
    H qb (List.prefix_refl qb) _
  intro qs
  induction qs using List.reverseRecOn with
  | nil => exact fun hqs => step [] hqs fun qs' h' e => absurd (List.prefix_nil.1 h') e
  | append_singleton qs y ih =>
    intro hqs
    have hqs₁ : qs <+: qb := (List.prefix_append qs [y]).trans hqs
    refine step _ hqs fun qs' h' e => ?_
    rcases List.prefix_concat_iff.1 h' with h' | h'
    · exact absurd h' e
    · exact Kernel.IntLoads.prefix (ih hqs₁ _) h'

/-- **A load of a footprint's path that is no struct's has a value**, for every footprint, its
buffers read, written or both: under the premises of `Kernel.Foot.load_valBelow` but `hld` and
`hJ` (`hkd`, each block before the last keeps data), for each `load` effect of the last block of
`(l, ds, S) :: qb` whose statement in `fn` is not a load of a struct (`hns`), its node
`SNode.load lbl pc p` has a value at that block's entry valuation, for a load of a float type
`.fp ft` a word of `ft`'s width, for a load of an integer type `.int w` a word of width `w`:
`Kernel.Foot.load_ints` gives the held integer loads at the last block's node count, which bounds
each node of that block. -/
theorem Kernel.Foot.load_val {P : Program} {fn : Func}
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
    (hkd : ∀ qs y, qs ++ [y] <+: qb → Kernel.Foot.KeepsData
      ((Valuation.entry (c k) n M f).lastWith false l S qs).1
      ((Valuation.entry (c k) n M f).lastWith false l S qs).2.2)
    {lbl pc : Nat} {p : SVal} (he : SEff.load lbl pc p ∈
        ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.effs)
    (hns : (!(fn.stmtAt lbl pc matches some ⟨_, .load _ (.struct _) _ _, _⟩)) = true)
    (hfn : P.entry fn.name = some fn := by mojo_entry) :
    ∃ v, (SNode.load lbl pc p).eval ((Valuation.entry (c k) n M f).lastWith false l S qb).1
        (vals ((Valuation.entry (c k) n M f).lastWith false l S qb).1
        ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.nodes) = .ok v ∧
      (∀ dst vol ft o al md, fn.stmtAt lbl pc = some ⟨dst, .load vol (.fp ft) o al, md⟩ →
        ∃ b, v = .bits ft.fmt.bitWidth b) ∧
      ∀ dst vol w o al md, fn.stmtAt lbl pc = some ⟨dst, .load vol (.int w) o al, md⟩ →
        ∃ b, v = .bits w b :=
  Kernel.Foot.load_valBelow hF hL hn hP h hk hf hM n hp hqb hx hd hkd
    (Kernel.Foot.load_ints hF hL hn hP h hk hf hM n hp hqb hx hd hkd hfn) he (fun _ _ h => h) hns
    hfn

-- `Kernel.Foot.load_val`'s form at ac3e8c89, without the clause for an integer type: it
-- follows.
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
    (hkd : ∀ qs y, qs ++ [y] <+: qb → Kernel.Foot.KeepsData
      ((Valuation.entry (c k) n M f).lastWith false l S qs).1
      ((Valuation.entry (c k) n M f).lastWith false l S qs).2.2)
    {lbl pc : Nat} {p : SVal} (he : SEff.load lbl pc p ∈
        ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.effs)
    (hns : (!(fn.stmtAt lbl pc matches some ⟨_, .load _ (.struct _) _ _, _⟩)) = true)
    (hfn : P.entry fn.name = some fn := by mojo_entry) :
    ∃ v, (SNode.load lbl pc p).eval ((Valuation.entry (c k) n M f).lastWith false l S qb).1
        (vals ((Valuation.entry (c k) n M f).lastWith false l S qb).1
        ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.nodes) = .ok v ∧
      ∀ dst vol ft o al md, fn.stmtAt lbl pc = some ⟨dst, .load vol (.fp ft) o al, md⟩ →
        ∃ b, v = .bits ft.fmt.bitWidth b :=
  (Kernel.Foot.load_val hF hL hn hP h hk hf hM n hp hqb hx hd hkd he hns hfn).imp
    fun _ h => ⟨h.1, h.2.1⟩

/-- **The loads `Kernel.floatV` reads have words at every prefix**, for every footprint: under
the premises of `Kernel.Foot.load_val` (`hkd`, each block before the last keeps data), at every
fuel and float type `ft`, for each prefix `qs` of `qb` and `load` node `j` of the last block of
`(l, ds, S) :: qs` that `Kernel.floatV` accepts at depth 0 (a load of `ft` its block's effects
hold), node `j`'s value in that block's node values is a word of `ft`'s width: the premise
`Kernel.floatV_val` asks, from `Kernel.Foot.load_val` at `qs` (`Kernel.vals_ordered`). -/
theorem Kernel.Foot.load_words {P : Program} {fn : Func}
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
    (hkd : ∀ qs y, qs ++ [y] <+: qb → Kernel.Foot.KeepsData
      ((Valuation.entry (c k) n M f).lastWith false l S qs).1
      ((Valuation.entry (c k) n M f).lastWith false l S qs).2.2)
    (hfn : P.entry fn.name = some fn := by mojo_entry) (fuel : Nat) (ft : FloatTy) :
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
  unfold Kernel.floatV Kernel.floatR Kernel.floatAt at h0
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
  obtain ⟨v, hv, hb, -⟩ := Kernel.Foot.load_val hF hL hn hP h hk hf hM n hp hqs' hx' hd'
    (fun qs' y h' => hkd qs' y (h'.trans hqs)) he' (by rw [hst]; rfl) hfn
  obtain ⟨b, rfl⟩ := hb _ _ _ _ _ _ hst
  exact ⟨b, by rw [Kernel.vals_ordered hS hj, hv]⟩

/-- **A held integer load after stores of loaded words is a word**, for every footprint: under
the premises of `Kernel.Foot.loadAfter_valBelow` but `hld` and `hJ` (`hkd`, each block before the
last keeps data), for each `load` effect of the last block of `(l, ds, S) :: qb` whose statement
loads an integer of width `w` and effects `es` that are the first of that block's effects (`hes`)
and store only loaded words (`Kernel.storesLoaded`), the node `SNode.loadAfter lbl pc p es` is a
word of width `w` at that block's entry valuation: `Kernel.Foot.load_ints` gives the held integer
loads at the last block's node count, which bounds each node of that block. -/
theorem Kernel.Foot.loadAfter_val {P : Program} {fn : Func}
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
    (hkd : ∀ qs y, qs ++ [y] <+: qb → Kernel.Foot.KeepsData
      ((Valuation.entry (c k) n M f).lastWith false l S qs).1
      ((Valuation.entry (c k) n M f).lastWith false l S qs).2.2)
    {lbl pc : Nat} {p : SVal} {es : List SEff} (he : SEff.load lbl pc p ∈
        ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.effs)
    (hes : es <+: ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.effs)
    (hsl : Kernel.storesLoaded fn ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2 es
      = true)
    {dst : Option Nat} {vol : Bool} {w : Nat} {o : TValue} {al : Option Nat}
    {md : List (String × Nat)} (hst : fn.stmtAt lbl pc = some ⟨dst, .load vol (.int w) o al, md⟩)
    (hfn : P.entry fn.name = some fn := by mojo_entry) :
    ∃ b : BitVec w, (SNode.loadAfter lbl pc p es).eval
        ((Valuation.entry (c k) n M f).lastWith false l S qb).1
        (vals ((Valuation.entry (c k) n M f).lastWith false l S qb).1
        ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.nodes) = .ok (.bits w b) :=
  Kernel.Foot.loadAfter_valBelow hF hL hn hP h hk hf hM n hp hqb hx hd hkd
    (Kernel.Foot.load_ints hF hL hn hP h hk hf hM n hp hqb hx hd hkd hfn) he hes hsl hst
    (fun _ _ h => h) hfn

/-- **Elements each encoded as data bytes are encoded as data bytes, unpadded**, for every
layout `l`, type `t` and elements `xs` each of whose encodings at `t` is bytes of data (`.byte`):
`l.encodeAll t xs 0`, at stride 0 as a vector's (no padding), is bytes of data. -/
theorem Kernel.encodeAll_data {l : Layout} {t : Ty} :
    ∀ {xs : List Val} {bs : List MemByte},
      (∀ x ∈ xs, ∀ bs, l.encode t x = some bs → ∀ y ∈ bs, ∃ z, y = .byte z) →
      l.encodeAll t xs 0 = some bs → ∀ y ∈ bs, ∃ z, y = .byte z
  | [], _, _, h => by
    simp only [Layout.encodeAll, Option.some.injEq] at h
    subst h
    simp
  | x :: xs, bs, hx, h => by
    cases hb : l.encode t x with
    | none => simp [Layout.encodeAll, hb] at h
    | some b =>
      cases hr : l.encodeAll t xs 0 with
      | none => simp [Layout.encodeAll, hb, hr] at h
      | some r =>
        simp [Layout.encodeAll, hb, hr] at h
        subst h
        intro y hy
        rcases List.mem_append.1 hy with hy | hy
        · exact hx x List.mem_cons_self b hb y hy
        · exact Kernel.encodeAll_data (fun x' hx' => hx x' (List.mem_cons_of_mem _ hx')) hr y hy

/-- **The zero of a buffer's element type is encoded as data bytes**, for every layout `l` and
type `t` that `Kernel.dataTy` accepts (an integer type of whole bytes, a float type, or a vector
of one): each byte of the encoding at `t` of the zero `l.zero t` gives is a byte of data
(`.byte`): a word (`Kernel.encode_word_data`) or a vector of words (`Kernel.encodeAll_data`). -/
theorem Kernel.zero_data {l : Layout} {t : Ty} {z : Val} (ht : Kernel.dataTy t = true)
    (hz : l.zero t = some z) : ∀ bs, l.encode t z = some bs → ∀ x ∈ bs, ∃ y, x = .byte y := by
  have hs : ∀ s, ((∃ w, s = .int w) ∨ ∃ f, s = .fp f) → ∀ z, l.zero s = some z →
      ∀ bs, l.encode s z = some bs → ∀ x ∈ bs, ∃ y, x = .byte y := by
    intro s hs z hz bs he
    refine Kernel.encode_word_data hs ?_ he
    rcases hs with ⟨w, rfl⟩ | ⟨f, rfl⟩
    · simp only [Layout.zero, Option.some.injEq] at hz
      exact ⟨_, _, hz.symm⟩
    · simp only [Layout.zero, Option.some.injEq] at hz
      exact ⟨_, _, hz.symm⟩
  have helt : ∀ s, Kernel.dataElt s = true → (∃ w, s = .int w) ∨ ∃ f, s = .fp f := by
    intro s h
    cases s with
    | int w => exact .inl ⟨w, rfl⟩
    | fp f => exact .inr ⟨f, rfl⟩
    | _ => simp [Kernel.dataElt] at h
  cases t with
  | vec n s =>
    simp only [Layout.zero] at hz
    obtain ⟨z₀, hz₀, rfl⟩ := Option.map_eq_some_iff.1 hz
    intro bs he
    simp only [Layout.encode] at he
    split at he
    · exact Kernel.encodeAll_data (fun x hx => by
        rw [List.eq_of_mem_replicate hx]; exact hs s (helt s ht) z₀ hz₀) he
    · cases he
  | int w => exact hs _ (.inl ⟨w, rfl⟩) z hz
  | fp f => exact hs _ (.inr ⟨f, rfl⟩) z hz
  | _ => simp [Kernel.dataTy, Kernel.dataElt] at ht

/-- **The stores of a footprint's path store values that encode at their types, as data
bytes**, for every footprint: under the premises of `Kernel.Foot.load_val` (`hkd`, each block
before the last keeps data), each `store` effect of the last block of `(l, ds, S) :: qb` has a
value at that block's entry valuation that encodes at its statement's type, each byte of the
encoding a byte of data (`.byte`): the premise `hv` `Kernel.Foot.walk_run` asks, and the data
`Kernel.Foot.keepsData_at` asks. `Kernel.footOf_store_at` gives the statement's type `t` and
`Kernel.defV`: a word of `t`'s width (`Kernel.wordW_val`, a held integer load's word by
`Kernel.Foot.load_ints`; a bitcast of a float, `Kernel.castFW_val`) or a float of `t`
(`Kernel.floatWith_val` on the loads' words, `Kernel.Foot.load_words`), each encoded as data
(`Kernel.encode_word_data`), or a `zeroinitializer` of `t` whose zero encodes at `t`
(`Kernel.zeroAt_encode`), the node's value (`Kernel.nodeOf_val`), as data since `t` is a
buffer's element type (`Kernel.dataTy`, from `Kernel.Foot.acc_ptrBelow`; `Kernel.zero_data`). -/
theorem Kernel.Foot.store_vals {P : Program} {fn : Func}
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
    (hkd : ∀ qs y, qs ++ [y] <+: qb → Kernel.Foot.KeepsData
      ((Valuation.entry (c k) n M f).lastWith false l S qs).1
      ((Valuation.entry (c k) n M f).lastWith false l S qs).2.2)
    (hfn : P.entry fn.name = some fn := by mojo_entry) :
    ∀ lbl pc v p, SEff.store lbl pc v p ∈
        ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.effs →
      ∃ x, v.eval ((Valuation.entry (c k) n M f).lastWith false l S qb).1 (vals
          ((Valuation.entry (c k) n M f).lastWith false l S qb).1
          ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.nodes) = .ok x ∧
        ∀ dst vol t pv sp pv' al md,
          ((Valuation.entry (c k) n M f).lastWith false l S qb).1.stmt lbl pc
              = some ⟨dst, .store vol (.mk t pv) (.mk (.ptr sp) pv') al, md⟩ →
          (P.layout.encode t x).isSome = true ∧
            ∀ bs, P.layout.encode t x = some bs → ∀ b ∈ bs, ∃ y, b = .byte y := by
  intro lbl pc v p hs
  obtain ⟨hkn, hPr, hfn', hE, hsc, ho⟩ := Kernel.Foot.entry_words hF hP h hk hf M n hp hqb hfn
  have hfq : ((Valuation.entry (c k) n M f).lastWith false l S qb).1.fn = fn :=
      (Valuation.lastWith_k false _ l S qb).2.1.trans hfn'
  obtain ⟨dst, vol, t, pv, o, al, md, hst, hdef⟩ :=
    Kernel.footOf_store_at hF hp hqb false _ lbl pc v p hs
  have hdt : Kernel.dataTy t = true := by
    obtain ⟨dst', vol', t', pv₁, sp, pv₂, al', md', hs', -, -, -, -, -, -, -, -, -, -, -, -, -, -,
      -, hdt, -⟩ := Kernel.Foot.acc_ptrBelow hF hL hn hP h hk hf hM n hp hqb hx hd
        (Kernel.Foot.load_ints hF hL hn hP h hk hf hM n hp hqb hx hd hkd hfn) hfn _ hs
        fun _ _ h => h
    rw [Valuation.stmt, hfq, hst] at hs'
    cases hs'
    exact hdt
  suffices hx' : ∃ x, v.eval ((Valuation.entry (c k) n M f).lastWith false l S qb).1
      (vals ((Valuation.entry (c k) n M f).lastWith false l S qb).1
      ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.nodes) = .ok x ∧
      (P.layout.encode t x).isSome = true ∧
        ∀ bs, P.layout.encode t x = some bs → ∀ b ∈ bs, ∃ y, b = .byte y by
    obtain ⟨x, hx', he⟩ := hx'
    refine ⟨x, hx', fun dst' vol' t' pv₁ sp pv₂ al' md' hs' => ?_⟩
    rw [Valuation.stmt, hfq, hst] at hs'
    cases hs'
    exact he
  unfold Kernel.defV Kernel.defVAt Kernel.defVIn at hdef
  rw [Bool.or_eq_true] at hdef
  rcases hdef with hw | hz
  · cases t with
    | int w =>
      have hil := Kernel.Foot.load_ints hF hL hn hP h hk hf hM n hp hqb hx hd hkd hfn
      rw [Bool.or_eq_true] at hw
      rcases hw with hw | hw
      · obtain ⟨b, hb⟩ := Kernel.wordW_val hF hL hkn hsc hPr hfn' hE 12 hx ho (fun _ => hil)
          (by simpa [Kernel.wordWith] using hw)
        exact ⟨_, hb, by simp [Layout.encode],
          fun bs hbs => Kernel.encode_word_data (.inl ⟨w, rfl⟩) ⟨_, _, rfl⟩ hbs⟩
      · obtain ⟨b, hb⟩ := Kernel.castFW_val hF hL hkn hsc hPr hfn' hE 8 hx ho hil
          (Kernel.Foot.load_words hF hL hn hP h hk hf hM n hp hqb hx hd hkd hfn _) hw
        exact ⟨_, hb, by simp [Layout.encode],
          fun bs hbs => Kernel.encode_word_data (.inl ⟨w, rfl⟩) ⟨_, _, rfl⟩ hbs⟩
    | fp ft =>
      obtain ⟨b, hb⟩ := Kernel.floatWith_val hF hL hkn hsc hPr hfn' hE 12 hx ho
        (Kernel.Foot.load_ints hF hL hn hP h hk hf hM n hp hqb hx hd hkd hfn)
        (Kernel.Foot.load_words hF hL hn hP h hk hf hM n hp hqb hx hd hkd hfn _ ft) hw
      exact ⟨_, hb, by simp [Layout.encode],
        fun bs hbs => Kernel.encode_word_data (.inr ⟨ft, rfl⟩) ⟨_, _, rfl⟩ hbs⟩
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
      refine ⟨z, e z ?_, hze, Kernel.zero_data hdt hz'⟩
      simp only [SNode.eval, SNode.evalMore, Valuation.stmt, k2, hfn', hst', hop, k1, hPr, hz']
      rfl
    · exact absurd hz Bool.false_ne_true

/-- **A path's block keeps data when the blocks before it do**, for every footprint, its buffers
read, written or both: under the premises of `Kernel.Foot.load_val` (`hkd`, each block before
the last of `(l, ds, S) :: qb` keeps data), the last block keeps data at its entry valuation
(`Kernel.Foot.KeepsData`): a `load` keeps the blocks (`SEff.apply_load_blocks`); a `store`
writes its value's encoding, bytes of data (`Kernel.Foot.store_vals`, `Mem.store_dataBytes`); an
`alloca` or a lifetime marker has no pointer (`Kernel.Foot.acc_ptrBelow`, the paths without
`alloca`s). -/
theorem Kernel.Foot.keepsData_at {P : Program} {fn : Func}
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
    (hkd : ∀ qs y, qs ++ [y] <+: qb → Kernel.Foot.KeepsData
      ((Valuation.entry (c k) n M f).lastWith false l S qs).1
      ((Valuation.entry (c k) n M f).lastWith false l S qs).2.2)
    (hfn : P.entry fn.name = some fn := by mojo_entry) :
    Kernel.Foot.KeepsData ((Valuation.entry (c k) n M f).lastWith false l S qb).1
      ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2 := by
  obtain ⟨-, hPr, -⟩ := Kernel.start_entry h hk hf M n hfn
  have hPr' : ((Valuation.entry (c k) n M f).lastWith false l S qb).1.ctx.prog = P := by
    rw [(Valuation.lastWith_k false _ l S qb).1]; exact hPr
  have hE := fun e he => Kernel.Foot.acc_ptrBelow hF hL hn hP h hk hf hM n hp hqb hx hd
    (Kernel.Foot.load_ints hF hL hn hP h hk hf hM n hp hqb hx hd hkd hfn) hfn e he fun _ _ h => h
  have hv := Kernel.Foot.store_vals hF hL hn hP h hk hf hM n hp hqb hx hd hkd hfn
  intro e he M₁ M₂ happ cb size hm
  have hpe := hE e he
  cases e with
  | load lbl pc p =>
    unfold Mem.DataBytes at hm ⊢
    rw [SEff.apply_load_blocks happ]
    exact hm
  | store lbl pc v p =>
    obtain ⟨dst, vol, t, pv, sp, pv', al, md, hs, -⟩ := hpe
    obtain ⟨x, hxv, hdat⟩ := hv lbl pc v p he
    simp only [SEff.apply, hs] at happ
    obtain ⟨x', hx', happ⟩ := Except.bind_eq_ok.1 happ
    rw [hxv] at hx'
    cases hx'
    obtain ⟨_, -, happ⟩ := Except.bind_eq_ok.1 happ
    obtain ⟨_, -, happ⟩ := Except.bind_eq_ok.1 happ
    rw [hPr'] at happ
    exact Mem.store_dataBytes (hdat _ _ _ _ _ _ _ _ hs).2 happ hm
  | alloca => exact (hpe : False).elim
  | live => exact (hpe : False).elim

/-- **Each block of a footprint's path keeps data**, for every footprint, its buffers read,
written or both: under the premises of `Kernel.Foot.acc_ptr`, for every prefix `qs` of `qb`,
the last block of `(l, ds, S) :: qs` keeps data at its entry valuation
(`Kernel.Foot.KeepsData`): `Kernel.Foot.keepsData_at` at each prefix in turn, the shorter
prefixes giving its premise `hkd`. The conjunct on data of `Kernel.Foot.Step`
(`Kernel.Foot.step_of_foot`), with no premise on the buffers: a buffer both read and written
keeps the data of its extent. -/
theorem Kernel.Foot.walk_keepsData {P : Program} {fn : Func}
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
    ∀ qs, qs <+: qb → Kernel.Foot.KeepsData
      ((Valuation.entry (c k) n M f).lastWith false l S qs).1
      ((Valuation.entry (c k) n M f).lastWith false l S qs).2.2 := by
  suffices H : ∀ qs, qs <+: qb → ∀ qs₀, qs₀ <+: qs → Kernel.Foot.KeepsData
      ((Valuation.entry (c k) n M f).lastWith false l S qs₀).1
      ((Valuation.entry (c k) n M f).lastWith false l S qs₀).2.2 from
    fun qs hqs => H qs hqs qs (List.prefix_refl qs)
  intro qs
  induction qs using List.reverseRecOn with
  | nil =>
    intro hqs qs₀ h0
    obtain rfl := List.prefix_nil.1 h0
    obtain ⟨hqs', hx', hd'⟩ := Kernel.Foot.prefix_walk hqb hx hd hqs
    exact Kernel.Foot.keepsData_at hF hL hn hP h hk hf hM n hp hqs' hx' hd'
      (fun qs' y h' => absurd (List.prefix_nil.1 h') (by simp)) hfn
  | append_singleton qs y ih =>
    intro hqs qs₀ h0
    have hqs₁ : qs <+: qb := (List.prefix_append qs [y]).trans hqs
    rcases List.prefix_concat_iff.1 h0 with rfl | h0
    · obtain ⟨hqs', hx', hd'⟩ := Kernel.Foot.prefix_walk hqb hx hd hqs
      refine Kernel.Foot.keepsData_at hF hL hn hP h hk hf hM n hp hqs' hx' hd'
        (fun qs' y' h' => ?_) hfn
      rcases List.prefix_concat_iff.1 h' with h' | h'
      · obtain ⟨rfl, -⟩ := List.append_inj' h' rfl
        exact ih hqs₁ qs' (List.prefix_refl _)
      · exact ih hqs₁ qs' ((List.prefix_append qs' [y']).trans h')
    · exact ih hqs₁ qs₀ h0

-- `Kernel.Foot.load_val`'s form before `hkd`, for a footprint with no buffer both read and
-- written (`hro`).
example {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid}
    {c : Nat → Ctx} (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : noAlloca paths = true) (_hro : F.bufs.all (fun e => !(e.reads && e.writes)) = true)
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
    (hfn : P.entry fn.name = some fn := by mojo_entry) :
    ∃ v, (SNode.load lbl pc p).eval ((Valuation.entry (c k) n M f).lastWith false l S qb).1
        (vals ((Valuation.entry (c k) n M f).lastWith false l S qb).1
        ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.nodes) = .ok v ∧
      ∀ dst vol ft o al md, fn.stmtAt lbl pc = some ⟨dst, .load vol (.fp ft) o al, md⟩ →
        ∃ b, v = .bits ft.fmt.bitWidth b :=
  (Kernel.Foot.load_val hF hL hn hP h hk hf hM n hp hqb hx hd
    (fun qs y h' => Kernel.Foot.walk_keepsData hF hL hn hP h hk hf hM n hp hqb hx hd hfn qs
      ((List.prefix_append qs [y]).trans h')) he hns hfn).imp fun _ h => ⟨h.1, h.2.1⟩

-- `Kernel.Foot.load_words`' form before `hkd`, for a footprint with no buffer both read and
-- written (`hro`).
example {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid}
    {c : Nat → Ctx} (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : noAlloca paths = true) (_hro : F.bufs.all (fun e => !(e.reads && e.writes)) = true)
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
    (hfn : P.entry fn.name = some fn := by mojo_entry) (fuel : Nat) (ft : FloatTy) :
    ∀ qs, qs <+: qb → ∀ j lbl pc p,
      ((Valuation.entry (c k) n M f).lastWith false l S qs).2.2.nodes[j]? = some (.load lbl pc p) →
      Kernel.floatV fn fuel 0 (((l, ds, S) :: qs).map (·.2.2)).reverse ft (.node j) = true →
      ∃ b : BitVec ft.fmt.bitWidth, (vals
          ((Valuation.entry (c k) n M f).lastWith false l S qs).1
          ((Valuation.entry (c k) n M f).lastWith false l S qs).2.2.nodes)[j]?
          = some (.ok (.bits _ b)) :=
  Kernel.Foot.load_words hF hL hn hP h hk hf hM n hp hqb hx hd
    (fun qs y h' => Kernel.Foot.walk_keepsData hF hL hn hP h hk hf hM n hp hqb hx hd hfn qs
      ((List.prefix_append qs [y]).trans h')) hfn fuel ft

-- `Kernel.Foot.store_vals`' form before `hkd` and the data bytes, for a footprint with no buffer
-- both read and written (`hro`).
example {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid}
    {c : Nat → Ctx} (hF : Kernel.footOf P fn paths = some F) (hL : F.launch L = true)
    (hn : noAlloca paths = true) (_hro : F.bufs.all (fun e => !(e.reads && e.writes)) = true)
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
    (hfn : P.entry fn.name = some fn := by mojo_entry) :
    ∀ lbl pc v p, SEff.store lbl pc v p ∈
        ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.effs →
      ∃ x, v.eval ((Valuation.entry (c k) n M f).lastWith false l S qb).1 (vals
          ((Valuation.entry (c k) n M f).lastWith false l S qb).1
          ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.nodes) = .ok x ∧
        ∀ dst vol t pv sp pv' al md,
          ((Valuation.entry (c k) n M f).lastWith false l S qb).1.stmt lbl pc
              = some ⟨dst, .store vol (.mk t pv) (.mk (.ptr sp) pv') al, md⟩ →
          (P.layout.encode t x).isSome = true :=
  fun lbl pc v p hs => (Kernel.Foot.store_vals hF hL hn hP h hk hf hM n hp hqb hx hd
    (fun qs y h' => Kernel.Foot.walk_keepsData hF hL hn hP h hk hf hM n hp hqb hx hd hfn qs
      ((List.prefix_append qs [y]).trans h')) hfn
    lbl pc v p hs).imp fun _ ⟨hx', he⟩ => ⟨hx', fun dst vol t pv sp pv' al md hs' =>
      (he dst vol t pv sp pv' al md hs').1⟩

/-- **Each access of a footprint's path has its pointer**, for every footprint: under the
premises of `Kernel.Foot.acc_ptrBelow` but `hld`, each effect of the last block of
`(l, ds, S) :: qb` (`Valuation.lastWith`) has its pointer there (`Kernel.Foot.PtrAt`, layout
`P.layout`, element thread `k`'s cell `Kernel.cellOf`), unconditionally, with no premise on any
operand's value: the blocks before the last keep data (`Kernel.Foot.walk_keepsData`), so the held
integer loads are words at the last block's node count (`Kernel.Foot.load_ints`), which bounds
each node of that block. -/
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
    (hfn : P.entry fn.name = some fn := by mojo_entry) :
    ∀ x ∈ ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.effs,
      Kernel.Foot.PtrAt F fn args P.layout (Kernel.cellOf fn L k)
        ((Valuation.entry (c k) n M f).lastWith false l S qb).1
        (vals ((Valuation.entry (c k) n M f).lastWith false l S qb).1
          ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.nodes) x :=
  fun y hy => Kernel.Foot.acc_ptrBelow hF hL hn hP h hk hf hM n hp hqb hx hd
    (Kernel.Foot.load_ints hF hL hn hP h hk hf hM n hp hqb hx hd
      (fun qs y' h' => Kernel.Foot.walk_keepsData hF hL hn hP h hk hf hM n hp hqb hx hd hfn qs
        ((List.prefix_append qs [y']).trans h')) hfn) hfn y hy fun _ _ h => h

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
    (hfn : P.entry fn.name = some fn := by mojo_entry)
    (hst : Kernel.fnStride fn = none) :
    ∀ x ∈ ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.effs,
      Kernel.Foot.PtrAt F fn args P.layout k
        ((Valuation.entry (c k) n M f).lastWith false l S qb).1
        (vals ((Valuation.entry (c k) n M f).lastWith false l S qb).1
          ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.nodes) x := by
  have h' := Kernel.Foot.acc_ptr hF hL hn hP h hk hf hM n hp hqb hx hd hfn
  rwa [Kernel.cellOf_none L hst] at h'

/-- **The effects of a path's block run when its stores' values encode**, for every footprint:
under the premises of `Kernel.Foot.acc_ptr`, if each store of the last block of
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
    (hfn : P.entry fn.name = some fn := by mojo_entry) :
    ∃ me, SEff.run ((Valuation.entry (c k) n M f).lastWith false l S qb).1
      (vals ((Valuation.entry (c k) n M f).lastWith false l S qb).1
        ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.nodes)
      ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.effs = .ok me := by
  obtain ⟨-, hPr, -⟩ := Kernel.start_entry h hk hf M n hfn
  obtain ⟨hsh, -⟩ := Kernel.Foot.walk_keeps hF hn hP h hk hf hM n hp hqb hx hfn
  rw [SEff.run]
  exact Kernel.Foot.run_ptr hP (by rw [(Valuation.lastWith_k false _ l S qb).1]; exact hPr)
    (Kernel.Foot.acc_ptr hF hL hn hP h hk hf hM n hp hqb hx hd hfn) hv
    fun e he _ cb hcb x hx => by
      obtain ⟨bs, hb, -⟩ := hM.2 e he cb hcb x (Grid.start_blocks h hx)
      obtain ⟨bs', hb'⟩ := hsh cb _ hb
      exact ⟨bs', hb'⟩

end MojoProof.Sym
