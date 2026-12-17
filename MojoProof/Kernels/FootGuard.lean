import MojoProof.Kernels.FootPtr
import MojoProof.Kernels.FootStep

/-!
# Every path's guard of a footprint's kernel at every start

`Kernel.Foot.guard_of_foot`: for every footprint `Kernel.footOf` gives with no `alloca` and no
path whose last block exits by a `phi`, its buffers read, written or both, each path's
`PathGuard` at every thread's entry valuation on every memory of `Kernel.Foot.Keeps`, the premise
`hG` of `Kernel.safe_of_foot`; `Kernel.safe_of_foot_ro`: `Kernel.safe_of_foot` without `hG`, and
`Kernel.safe_of_edges_ro`: `Kernel.safe_of_edges` without `hG`, the paths read on their edges.
`Kernel.Foot.block_holds` gives each obligation of a path's block at its entry valuation: its
`.mem` case is `Kernel.Foot.walk_run` with the stores' values (`Kernel.Foot.store_vals`, in
MojoProof/Kernels/FootPtr.lean with the loads' `Kernel.Foot.load_val` and the data each block
keeps, `Kernel.Foot.walk_keepsData`), its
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
    (hfn : P.entry fn.name = some fn := by mojo_entry) :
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

/-- **A node `Kernel.total` accepts has a value**, for every footprint, its buffers read,
written or both: under the premises of `Kernel.Foot.acc_ptr`, at every fuel, each
operand `x` of the last block of `(l, ds, S) :: qb` that `Kernel.total` accepts at a list `sc`
of parameters each of which is a scalar's or a word's of the footprint or a `noundef` integer one
(`Kernel.defArgs`; `hs`) has a value at that block's entry valuation. By the node's kind
(`Kernel.nodeOf_val`): an integer operation, `icmp`, cast, minimum or maximum, special
register's call, float literal or constant (`Kernel.total_val`); a float operation or a bitcast to a float
(`Kernel.floatWith_val` on the loads' words, `Kernel.Foot.load_words`), a bitcast of a float to a
word (`Kernel.castFW_val`); a `getelementptr`, through the pointer of the effect of its
defining block that has it (`Kernel.Foot.acc_ptr` there, `Kernel.resolve_lastWith`); a `load`
not of a struct (`Kernel.Foot.load_val`, the blocks before keeping data by
`Kernel.Foot.walk_keepsData`), or a copy's in the path's first block
(`Kernel.Foot.copy_val`); an `extractvalue` at index 0 of a copy's load of a struct with a first
field (`SNode.extract_load`); a `select`, whose condition is an `i1` word
(`Kernel.condAtom_val`) and whose arms have values (`Kernel.wordW_val`, `Kernel.condAtom_val`),
the arm the condition's bit 0 picks. -/
theorem Kernel.Foot.total_holds {P : Program} {fn : Func}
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
    (hfn : P.entry fn.name = some fn := by mojo_entry) {fuel : Nat} {x : SVal} {sc : List Nat}
    (hs : ∀ q, sc.contains q = true →
      (F.scalars.map (·.param) ++ F.words.map (·.1) ++ Kernel.defArgs fn).contains q = true)
    (ht : Kernel.total P fn fuel sc (((l, ds, S) :: qb).map (·.2.2)).reverse x = true) :
    ∃ v, x.eval ((Valuation.entry (c k) n M f).lastWith false l S qb).1 (vals
        ((Valuation.entry (c k) n M f).lastWith false l S qb).1
        ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.nodes) = .ok v := by
  obtain ⟨hkn, hPr, hfn', hE, hsc, ho⟩ := Kernel.Foot.entry_words hF hP h hk hf M n hp hqb hfn
  replace hsc := fun r q' w hq hc => hsc r q' w hq (hs q' hc)
  have hkd := fun qs y (h' : qs ++ [y] <+: qb) => Kernel.Foot.walk_keepsData hF hL hn hP h hk hf
    hM n hp hqb hx hd hfn qs ((List.prefix_append qs [y]).trans h')
  have hld := Kernel.Foot.load_ints hF hL hn hP h hk hf hM n hp hqb hx hd hkd hfn
  have ht0 := ht
  unfold Kernel.total at ht
  split at ht
  all_goals try first
    | exact absurd ht Bool.false_ne_true
    | (rename_i hnd; exact Kernel.total_val hF hL hkn hsc hPr hfn' hE hx ho hnd rfl ht0)
    | exact (Kernel.floatWith_val hF hL hkn hsc hPr hfn' hE 8 hx ho hld
        (Kernel.Foot.load_words hF hL hn hP h hk hf hM n hp hqb hx hd hkd hfn fuel _) ht).elim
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
            ⟨_, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, hpv⟩⟩ := hpa
          · exact ⟨_, hpv⟩
          · exact ⟨_, hpv⟩
        | store lbl' pc' x' p' =>
          simp only [beq_iff_eq] at hyv
          subst hyv
          obtain ⟨_, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _,
            hpv⟩ := hpa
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
      obtain ⟨w, hw, -⟩ := Kernel.Foot.load_val hF hL hn hP h hk hf hM n hp hqs' hx' hd'
        (fun qs' y h' => hkd qs' y (h'.trans hq)) he' hns hfn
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
  · -- a `bitcast` between a word and a float of one width
    split at ht
    · exact (Kernel.floatWith_val hF hL hkn hsc hPr hfn' hE 8 hx ho hld
        (Kernel.Foot.load_words hF hL hn hP h hk hf hM n hp hqb hx hd hkd hfn fuel _) ht).elim
          fun _ hb => ⟨_, hb⟩
    · exact (Kernel.castFW_val hF hL hkn hsc hPr hfn' hE 8 hx ho hld
        (Kernel.Foot.load_words hF hL hn hP h hk hf hM n hp hqb hx hd hkd hfn fuel) ht).elim
          fun _ hb => ⟨_, hb⟩
    · exact absurd ht Bool.false_ne_true
  · -- a `select` on a defined comparison: the arm its condition's bit 0 picks
    rename_i c' t cnd a b hnd
    obtain ⟨qs, j, hq, rfl, -, e⟩ :=
      Kernel.nodeOf_val (V := Valuation.entry (c k) n M f) hx ho hnd
    obtain ⟨hx', ho'⟩ := Kernel.prefix_blocks hx ho hq
    simp only [Bool.and_eq_true, Bool.or_eq_true, Option.isSome_iff_exists] at ht
    obtain ⟨⟨hc, ha⟩, hb⟩ := ht
    have hldq : Kernel.IntLoads fn (Valuation.entry (c k) n M f) l S qs := hld.prefix hq
    obtain ⟨y, hy⟩ := Kernel.condAtom_val hF hL hkn hsc hPr hfn' hE hx' ho' hldq hc
    have arm : ∀ z : SVal, ((∃ w, Kernel.wordW P fn fuel sc 8
        (((l, ds, S) :: qs).map (·.2.2)).reverse z = some w) ∨
        Kernel.condAtom P fn fuel sc (((l, ds, S) :: qs).map (·.2.2)).reverse z = true) →
        ∃ v, z.eval ((Valuation.entry (c k) n M f).lastWith false l S qs).1
          (vals ((Valuation.entry (c k) n M f).lastWith false l S qs).1
            ((Valuation.entry (c k) n M f).lastWith false l S qs).2.2.nodes) = .ok v := by
      rintro z (⟨w, hw⟩ | hz)
      · obtain ⟨_, hb⟩ := Kernel.wordW_val hF hL hkn hsc hPr hfn' hE 8 hx' ho'
          (fun h => absurd h Bool.false_ne_true) hw
        exact ⟨_, hb⟩
      · obtain ⟨_, hb⟩ := Kernel.condAtom_val hF hL hkn hsc hPr hfn' hE hx' ho' hldq hz
        exact ⟨_, hb⟩
    obtain ⟨va, hva⟩ := arm a ha
    obtain ⟨vb, hvb⟩ := arm b hb
    exact ⟨_, e (if y.getLsbD 0 then va else vb) (by
      simp only [SNode.eval, hy, hva, hvb, bind, Except.bind]; rfl)⟩

-- `Kernel.Foot.total_holds`' statement before the footprint's words (commit 86946cd7).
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
    (hfn : P.entry fn.name = some fn := by mojo_entry) {fuel : Nat} {x : SVal} {sc : List Nat}
    (hs : ∀ q, sc.contains q = true →
      (F.scalars.map (·.param) ++ Kernel.defArgs fn).contains q = true)
    (ht : Kernel.total P fn fuel sc (((l, ds, S) :: qb).map (·.2.2)).reverse x = true) :
    ∃ v, x.eval ((Valuation.entry (c k) n M f).lastWith false l S qb).1 (vals
        ((Valuation.entry (c k) n M f).lastWith false l S qb).1
        ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.nodes) = .ok v :=
  Kernel.Foot.total_holds hF hL hn hP h hk hf hM n hp hqb hx hd hfn (fun q hq => by
    have h' := hs q hq
    simp only [List.contains_append, Bool.or_eq_true, or_assoc] at h' ⊢
    exact h'.imp_right Or.inr) ht

-- `Kernel.Foot.total_holds`' form with no buffer both read and written (`hro`).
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
    (hfn : P.entry fn.name = some fn := by mojo_entry) {fuel : Nat} {x : SVal}
    (ht : Kernel.total P fn fuel (F.scalars.map (·.param)) (((l, ds, S) :: qb).map (·.2.2)).reverse
      x = true) :
    ∃ v, x.eval ((Valuation.entry (c k) n M f).lastWith false l S qb).1 (vals
        ((Valuation.entry (c k) n M f).lastWith false l S qb).1
        ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.nodes) = .ok v :=
  Kernel.Foot.total_holds hF hL hn hP h hk hf hM n hp hqb hx hd hfn
    (fun _ h => by simp only [List.contains_append, h, Bool.true_or]) ht

-- `Kernel.Foot.total_holds`' statement before its list `sc` (commit 470ba3fc).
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
    (hfn : P.entry fn.name = some fn := by mojo_entry) {fuel : Nat} {x : SVal}
    (ht : Kernel.total P fn fuel (F.scalars.map (·.param)) (((l, ds, S) :: qb).map (·.2.2)).reverse
      x = true) :
    ∃ v, x.eval ((Valuation.entry (c k) n M f).lastWith false l S qb).1 (vals
        ((Valuation.entry (c k) n M f).lastWith false l S qb).1
        ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.nodes) = .ok v :=
  Kernel.Foot.total_holds hF hL hn hP h hk hf hM n hp hqb hx hd hfn
    (fun _ h => by simp only [List.contains_append, h, Bool.true_or]) ht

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
fuel and operand `x` of the last block of `(l, ds, S) :: qb` that `Kernel.gepOk` accepts at a
list `sc` of parameters each of which is a scalar's or a word's of the footprint or a `noundef`
integer one (`Kernel.defArgs`; `hs`) and at the footprint's buffers' parameters (`ht`): `x` has
a value at that block's entry valuation from thread `k`'s on `M`. Its node, of a prefix's last block
(`Kernel.nodeOf_val`), is a one-index `getelementptr` in space 0 or 1 (`Kernel.gepSpace_some`)
whose base is a buffer's pointer at offset 0 (`Kernel.Foot.Pre.base_val`) and whose index is a
word (`Kernel.wordW_val`), on a memory of the start's shape at the buffer's block
(`Kernel.Foot.Pre.start_shape`, `Kernel.lastWith_sameShape`): some value
(`Kernel.Foot.Pre.gep_ok`, `SNode.eval_gep_at`). Any other `x` is a buffer's base, the pointer
(`Kernel.Foot.Pre.base_val`, its block not number 0 by `Kernel.Foot.Pre.block_ne`). No premise on
the path's branches. -/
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
    (hfn : P.entry fn.name = some fn := by mojo_entry) {fuel : Nat} {x : SVal} {sc : List Nat}
    (hs : ∀ q, sc.contains q = true →
      (F.scalars.map (·.param) ++ F.words.map (·.1) ++ Kernel.defArgs fn).contains q = true)
    (ht : Kernel.gepOk P fn fuel sc (F.bufs.map (·.param))
      (((l, ds, S) :: qb).map (·.2.2)).reverse x = true) :
    ∃ v, x.eval ((Valuation.entry (c k) n M f).lastWith false l S qb).1 (vals
        ((Valuation.entry (c k) n M f).lastWith false l S qb).1
        ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.nodes) = .ok v := by
  obtain ⟨hkn, hPr, hfn', hE, hsc, ho⟩ := Kernel.Foot.entry_words hF hP h hk hf M n hp hqb hfn
  replace hsc := fun r q' w hq hc => hsc r q' w hq (hs q' hc)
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
    obtain ⟨b, hb⟩ := Kernel.wordW_val hF hL hkn hsc hPr hfn' hE 8 hx' ho'
      (fun h => absurd h Bool.false_ne_true) hw
    -- the `getelementptr` has a value on every memory of the buffer's shape, as the walk's is
    obtain ⟨cb, hcb, hg⟩ := Kernel.Foot.Pre.gep_ok hP heF ha fl src b
    have hbase := Kernel.Foot.Pre.base_val hP h hk hf (hM.1 k rfl) n hx' ho' hbi hcb
      (Kernel.Foot.Pre.block_ne hP heF hcb) (noAlloca_mem hn hp _ List.mem_cons_self)
      (fun x hx => noAlloca_mem hn hp x (List.mem_cons_of_mem _ ((hq.trans hqb).subset hx)))
      (Kernel.Foot.Keeps.space hP h hM heF hcb) hfn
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
  · -- the base itself: the pointer of a buffer of the footprint
    obtain ⟨i, hbi, hbs⟩ : ∃ i, Kernel.bufParam P.layout fn fuel
        (((l, ds, S) :: qb).map (·.2.2)).reverse x = some i ∧
        (F.bufs.map (·.param)).contains i = true := by
      cases hb : Kernel.bufParam P.layout fn fuel (((l, ds, S) :: qb).map (·.2.2)).reverse x with
      | none => rw [hb] at ht; cases ht
      | some i => rw [hb] at ht; exact ⟨i, rfl, ht⟩
    obtain ⟨e', heF, rfl⟩ : ∃ e' ∈ F.bufs, e'.param = i := by simpa using hbs
    obtain ⟨cb, hcb, -⟩ := hP.bufs e' heF
    exact ⟨_, Kernel.Foot.Pre.base_val hP h hk hf (hM.1 k rfl) n hx ho hbi hcb
      (Kernel.Foot.Pre.block_ne hP heF hcb) (noAlloca_mem hn hp _ List.mem_cons_self)
      (fun x hx => noAlloca_mem hn hp x (List.mem_cons_of_mem _ (hqb.subset hx)))
      (Kernel.Foot.Keeps.space hP h hM heF hcb) hfn⟩

-- `Kernel.Foot.gep_holds`' statement before the footprint's words (commit 86946cd7).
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
    (hfn : P.entry fn.name = some fn := by mojo_entry) {fuel : Nat} {x : SVal} {sc : List Nat}
    (hs : ∀ q, sc.contains q = true →
      (F.scalars.map (·.param) ++ Kernel.defArgs fn).contains q = true)
    (ht : Kernel.gepOk P fn fuel sc (F.bufs.map (·.param))
      (((l, ds, S) :: qb).map (·.2.2)).reverse x = true) :
    ∃ v, x.eval ((Valuation.entry (c k) n M f).lastWith false l S qb).1 (vals
        ((Valuation.entry (c k) n M f).lastWith false l S qb).1
        ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.nodes) = .ok v :=
  Kernel.Foot.gep_holds hF hL hn hP h hk hf hM n hp hqb hx hfn (fun q hq => by
    have h' := hs q hq
    simp only [List.contains_append, Bool.or_eq_true, or_assoc] at h' ⊢
    exact h'.imp_right Or.inr) ht

-- `Kernel.Foot.gep_holds`' statement before its list `sc` (commit 470ba3fc).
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
    (hfn : P.entry fn.name = some fn := by mojo_entry) {fuel : Nat} {x : SVal}
    (ht : Kernel.gepOk P fn fuel (F.scalars.map (·.param)) (F.bufs.map (·.param))
      (((l, ds, S) :: qb).map (·.2.2)).reverse x = true) :
    ∃ v, x.eval ((Valuation.entry (c k) n M f).lastWith false l S qb).1 (vals
        ((Valuation.entry (c k) n M f).lastWith false l S qb).1
        ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.nodes) = .ok v :=
  Kernel.Foot.gep_holds hF hL hn hP h hk hf hM n hp hqb hx hfn
    (fun _ h => by simp only [List.contains_append, h, Bool.true_or]) ht

/-- **Each obligation of a footprint's path's block holds at its entry valuation**, for every
footprint with no `alloca`, its buffers read, written or both: for every program `P`, kernel
`fn` that is its entry of its name (`hfn`, an auto-param), list of paths and footprint `F` that
`Kernel.footOf P fn paths` gives (`hF`), launch `L` of `F`'s launch test (`hL`), paths without
`alloca`s (`hn`), arguments `args` and memory `m` of `F.Pre` (`hP`), start `(g, c)` (`h`),
thread `k` of `g` (`hk`) with frame `f` (`hf`), memory `M` of `Kernel.Foot.Keeps` at `(· = k)`
(`hM`), step count `n`, path `(l, ds, S) :: q` of the list (`hp`) and prefix `qb` of `q` (`hqb`)
whose blocks, with `(l, ds, S)`, exit without `phi`s (`hx`) and whose exits go to the next block
from thread `k`'s entry valuation on `M` (`hd`): each condition of the last block of
`(l, ds, S) :: qb` holds at that block's entry valuation. A store's value is data bytes and the
blocks before keep data (`Kernel.Foot.store_vals`, `Kernel.Foot.walk_keepsData`), so a buffer both
read and written is read as data after a store into it. -/
theorem Kernel.Foot.block_holds {P : Program} {fn : Func}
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
    ∀ d ∈ (((l, ds, S) :: qb).getLast (List.cons_ne_nil _ _)).2.1,
      d.Holds ((Valuation.entry (c k) n M f).lastWith false l S qb).1
        (vals ((Valuation.entry (c k) n M f).lastWith false l S qb).1
          ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.nodes) := by
  intro d hd'
  have hok := Kernel.footOf_obl_at hF hp hqb false (Valuation.entry (c k) n M f) d hd'
  have hkd := fun qs y (h' : qs ++ [y] <+: qb) => Kernel.Foot.walk_keepsData hF hL hn hP h hk hf
    hM n hp hqb hx hd hfn qs ((List.prefix_append qs [y]).trans h')
  have hld := Kernel.Foot.load_ints hF hL hn hP h hk hf hM n hp hqb hx hd hkd hfn
  match d, hd', hok with
  | .mem es, _, hok =>
    have he : es = ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.effs := by
      simpa [Kernel.oblOk] using hok
    subst he
    exact Kernel.Foot.walk_run hF hL hn hP h hk hf hM n hp hqb hx hd
      (fun lbl pc v p hs => (Kernel.Foot.store_vals hF hL hn hP h hk hf hM n hp hqb hx hd
        hkd hfn lbl pc v p hs).imp
        fun _ ⟨hx', he⟩ => ⟨hx', fun dst vol t pv sp pv' al md hs' =>
          (he dst vol t pv sp pv' al md hs').1⟩) hfn
  | .ok x, hd', _ =>
    rcases Kernel.Foot.ok_holds hF hL hP h hk hf M n hp hqb hx hld hfn hd' with hv | ht | hg
    · exact hv
    · exact Kernel.Foot.total_holds hF hL hn hP h hk hf hM n hp hqb hx hd hfn (fun _ h => h) ht
    · exact Kernel.Foot.gep_holds hF hL hn hP h hk hf hM n hp hqb hx hfn (fun _ h => h) hg
  | .bool x, hd', _ =>
    obtain ⟨b, hb⟩ := Kernel.Foot.bool_holds hF hL hP h hk hf M n hp hqb hx hld hfn hd'
    exact ⟨1, b, hb⟩

-- `Kernel.Foot.block_holds`' form with no buffer both read and written (`hro`).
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
    ∀ d ∈ (((l, ds, S) :: qb).getLast (List.cons_ne_nil _ _)).2.1,
      d.Holds ((Valuation.entry (c k) n M f).lastWith false l S qb).1
        (vals ((Valuation.entry (c k) n M f).lastWith false l S qb).1
          ((Valuation.entry (c k) n M f).lastWith false l S qb).2.2.nodes) :=
  Kernel.Foot.block_holds hF hL hn hP h hk hf hM n hp hqb hx hd hfn

/-- **Every path's guard of a footprint's kernel at every start**, for every footprint with no
`alloca` and no path whose last block exits by a `phi`, its buffers read, written or both: for
every program `P`, kernel `fn` that is its entry of its name (`hfn`, an auto-param), list of
paths and footprint `F` that `Kernel.footOf P fn paths` gives (`hF`), paths without `alloca`s
(`hn`; a buffer's load reads data bytes, `Kernel.Foot.load_val`, whether or not a store wrote
them), paths none of whose last block exits by a `phi`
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
    (hn : noAlloca paths = true)
    (hr : (paths.all fun p => p.getLast?.all fun b => !(b.2.2.exit matches .phi ..)) = true)
    (hL : F.launch L = true) (hP : F.Pre fn P.layout args m)
    (hfn : P.entry fn.name = some fn := by mojo_entry) :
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
      (Kernel.Foot.block_holds (qb := []) hF hL hn hP h hk hf hM n hp (List.nil_prefix)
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
    have := Kernel.Foot.block_holds hF hL hn hP h hk hf hM n hp hqb (hx _ hqb) hd' hfn
    rw [List.take_succ_eq_append_getElem hi, Valuation.lastWith_append] at this ⊢
    generalize q[i] = b at this ⊢
    obtain ⟨li, dsi, Si⟩ := b
    intro d hd''
    exact this d (by simpa using hd'')

-- `Kernel.Foot.guard_of_foot`'s form with no buffer both read and written (`hro`).
example {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} (hF : Kernel.footOf P fn paths = some F)
    (hn : noAlloca paths = true) (_hro : F.bufs.all (fun e => !(e.reads && e.writes)) = true)
    (hr : (paths.all fun p => p.getLast?.all fun b => !(b.2.2.exit matches .phi ..)) = true)
    (hL : F.launch L = true) (hP : F.Pre fn P.layout args m)
    (hfn : P.entry fn.name = some fn := by mojo_entry) :
    ∀ ch ω g c, Grid.start P fn L args m ch ω = .ok (g, c) →
      ∀ k < g.threads.size, ∀ M f, Kernel.Foot.Keeps F fn args g.mem (· = k) M →
        (Grid.thread g k).frames = [f] →
        ∀ n, ∀ p ∈ paths, PathGuard false (Valuation.entry (c k) n M f) p :=
  Kernel.Foot.guard_of_foot hF hn hr hL hP hfn

/-- **`Kernel.safe_of_edges` without its premise `hG`**, for every footprint of the paths read
on their edges (`hF`, `Kernel.edges`) with no `alloca` and no path whose last block exits by a
`phi`: under `Kernel.safe_of_edges`'s other premises (the paths `hc` as a tree `ht`,
`Kernel.treeOk`, without
`alloca`s `hn`, the edges' test `he`, `Kernel.edgesOk`, the launch `hL`, the caller's side `hP`,
the module's check `hf`, its globals `hg`, and the auto-params `hfn` and `hsh`), with `hr` (no
path's last block exits by `Exit.phi`), the kernel is `Kernel.Safe` at the launch:
`Kernel.Foot.guard_of_foot` gives each path's guard on its edges, and `Kernel.guard_edges` the
path's own (`hG`). -/
theorem Kernel.safe_of_edges_ro {F : Kernel.Foot} {prog : Program} {fn : Func} {L : Launch}
    {args : List Val} {m : Mem} {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop}
    {paths : List (List (Nat × List Cond × Summary))}
    (hF : Kernel.footOf prog fn (paths.map (Kernel.edges fn)) = some F)
    (hc : coversEntryWith false prog fn paths = true) (ht : Kernel.treeOk paths = true)
    (hn : noAlloca paths = true) (he : paths.all (Kernel.edgesOk fn) = true)
    (hr : (paths.all fun p => p.getLast?.all fun b => !(b.2.2.exit matches .phi ..)) = true)
    (hL : F.launch L = true) (hP : F.Pre fn prog.layout args m)
    (hf : fn.check prog.module = .ok ())
    (hg : ∀ g ∈ prog.module.globals.toList,
      g.addrSpace = 3 ∧ (g.init = none ∧ g.isConst = false ∨ g.init = some .undef))
    (hfn : prog.entry fn.name = some fn := by mojo_entry)
    (hsh : sharedFits prog.layout prog.module.globals.toList L.dynShared = true := by rfl) :
    Kernel.Safe prog fn L args m adm (fun m => some m.blocks) := by
  have hr' : ((paths.map (Kernel.edges fn)).all fun p =>
      p.getLast?.all fun b => !(b.2.2.exit matches .phi ..)) = true := by
    rw [List.all_map]
    refine (congrArg paths.all (funext fun p => ?_)).trans hr
    simp only [Function.comp_apply, Kernel.edges_getLast?]
  exact Kernel.safe_of_edges hF hc ht hn he hL hP hf hg (fun ch ω g c h k hk M f hM hf p hp =>
    Kernel.guard_edges (Kernel.start_entry h hk hf M 0 hfn).2.2.1 (List.all_eq_true.1 he p hp)
      (Kernel.Foot.guard_of_foot hF ((Kernel.noAlloca_edges fn paths).trans hn) hr' hL hP hfn
        ch ω g c h k hk M f hM hf 0 _ (List.mem_map_of_mem hp))) hfn hsh

/-- **`Kernel.safe_of_foot` without its premise `hG`**, for every footprint with no `alloca` and
no path whose last block exits by a `phi`, its buffers read, written or both: under
`Kernel.safe_of_foot`'s other premises (the footprint `hF`, the entry's paths `hc` as a tree
`ht` without `alloca`s `hn`, the launch `hL`, the caller's side `hP`, the module's check `hf`, its
globals `hg`, and the auto-params `hfn`, `fn` its entry of its name, and `hsh`, the shared memory
placeable), with `hr` (no path's last block exits by a
branch into a block that begins with a `phi`, `Exit.phi`, as an acyclic join's can: no loop
test; the finite tree of paths, `ht` with the entry check `hc`, is what excludes a loop), the
kernel is `Kernel.Safe` at the launch:
`Kernel.Foot.guard_of_foot` gives `hG`. A corollary of `Kernel.safe_of_edges_ro`. -/
theorem Kernel.safe_of_foot_ro {F : Kernel.Foot} {prog : Program} {fn : Func} {L : Launch}
    {args : List Val} {m : Mem} {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop}
    {paths : List (List (Nat × List Cond × Summary))}
    (hF : Kernel.footOf prog fn paths = some F)
    (hc : coversEntryWith false prog fn paths = true) (ht : pathTree paths = true)
    (hn : noAlloca paths = true)
    (hr : (paths.all fun p => p.getLast?.all fun b => !(b.2.2.exit matches .phi ..)) = true)
    (hL : F.launch L = true) (hP : F.Pre fn prog.layout args m)
    (hf : fn.check prog.module = .ok ())
    (hg : ∀ g ∈ prog.module.globals.toList,
      g.addrSpace = 3 ∧ (g.init = none ∧ g.isConst = false ∨ g.init = some .undef))
    (hfn : prog.entry fn.name = some fn := by mojo_entry)
    (hsh : sharedFits prog.layout prog.module.globals.toList L.dynShared = true := by rfl) :
    Kernel.Safe prog fn L args m adm (fun m => some m.blocks) :=
  Kernel.safe_of_edges_ro (by rw [Kernel.edges_of_foot hF]; exact hF) hc
    (Kernel.treeOk_of_tree ht) hn (Kernel.edgesOk_of_foot hF) hr hL hP hf hg hfn hsh

-- `Kernel.safe_of_foot_ro`'s form with no buffer both read and written (`hro`).
example {F : Kernel.Foot} {prog : Program} {fn : Func} {L : Launch}
    {args : List Val} {m : Mem} {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop}
    {paths : List (List (Nat × List Cond × Summary))}
    (hF : Kernel.footOf prog fn paths = some F)
    (hc : coversEntryWith false prog fn paths = true) (ht : pathTree paths = true)
    (hn : noAlloca paths = true) (_hro : F.bufs.all (fun e => !(e.reads && e.writes)) = true)
    (hr : (paths.all fun p => p.getLast?.all fun b => !(b.2.2.exit matches .phi ..)) = true)
    (hL : F.launch L = true) (hP : F.Pre fn prog.layout args m)
    (hf : fn.check prog.module = .ok ())
    (hg : ∀ g ∈ prog.module.globals.toList,
      g.addrSpace = 3 ∧ (g.init = none ∧ g.isConst = false ∨ g.init = some .undef))
    (hfn : prog.entry fn.name = some fn := by mojo_entry)
    (hsh : sharedFits prog.layout prog.module.globals.toList L.dynShared = true := by rfl) :
    Kernel.Safe prog fn L args m adm (fun m => some m.blocks) :=
  Kernel.safe_of_foot_ro hF hc ht hn hr hL hP hf hg hfn hsh

end MojoProof.Sym
