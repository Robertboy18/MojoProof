import MojoProof.Kernels.Foot

/-!
# A footprint's facts along a run of a path

The facts the theorem over a launch family (docs/proofs/safe.md, "The theorem over a launch
family (plan)") chains along a thread's run of one of its kernel's paths, on top of the
footprint and the caller's side of it (`Kernel.footOf`, `Kernel.Foot.Pre`,
MojoProof/Kernels/Foot.lean). No module of the witness check imports it.

* `Sym.Kernel.footOf_bound`: every scalar of a footprint has a bound at most its sign bit, by its
  paths' accesses (`Sym.Kernel.pathAccs_bound`, `Sym.Kernel.effAcc_bound`,
  `Sym.Kernel.accOf_bound`, `Sym.Kernel.countBound_le`).
* `Sym.Kernel.Foot.Pre.guard_lt`: a guard taken as true along a path bounds the thread's number
  by its count's argument (`Kernel.wordArg`), at a valuation whose scalars' registers hold their
  arguments (`Sym.Kernel.Foot.Pre.scalar_regs`, the start frame's): `Sym.Kernel.guardCount_lt`
  with the count below its sign bit by `Sym.Kernel.footOf_bound`. With
  `Sym.Kernel.Foot.Pre.gep_eq` it puts the access's address inside its buffer.
* `Sym.Kernel.accOf_some`: an access of a footprint is a `getelementptr` on a buffer's
  parameter at an index a guard bounds by the count of the buffer's extent.
* `Sym.Kernel.Foot.Pre.taken_lt`: the same bound when the guard's block exits to the block the
  path takes next (`Exit.dest`): the condition the exit takes as true there has bit 0 set
  (`Sym.Kernel.taken_dest`), so is the `i1` true (`Sym.Kernel.guardCount_true`,
  `Sym.Kernel.icmpV_true`).
* `Sym.Kernel.pathAccs_guard`: a path's access is bounded by a guard of the conditions the path
  takes (`Kernel.taken`), the premise `ht` of `Sym.Kernel.Foot.Pre.taken_lt`
  (`Sym.Kernel.effAcc_guard` at each block).
* `Sym.WalkWith.dest_lastWith` and `Sym.WalkWith.taken_at`: on a walk (`WalkWith`, the path
  `pathTree_sound` gives), each block's exit at its entry valuation (`Valuation.lastWith`) goes
  to the next block's label; at the split of a path that `Sym.Kernel.pathAccs_guard` gives, the
  premises `h₁`, `ht` and `hd` of `Sym.Kernel.Foot.Pre.taken_lt` and its guard's context.
* `Sym.Thread.start_fn` and `Sym.Kernel.start_frame_fn`: each thread of a start has one frame,
  of the kernel, at its first statement: the premise `hfn` of `Sym.Kernel.Foot.Pre.taken_lt` at
  a thread's entry valuation.

The run's valuations along a path as the `lastWith` ones of its start frame (that a thread's
steps from its start are a walk's), the guard of the path a run takes (`PathGuard`), and the
theorem from `Kernel.Foot.Pre` to `Kernel.Safe` are not here.
-/

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- **A guard's count bound is at most the count's sign bit**: for every width `w` and truncation
width `tw`, `Kernel.countBound w tw ≤ 2 ^ (w - 1)`. -/
theorem Kernel.countBound_le (w : Nat) (tw : Option Nat) :
    Kernel.countBound w tw ≤ 2 ^ (w - 1) := by
  cases tw with
  | none => exact Nat.le_refl _
  | some t => exact Nat.min_le_left _ _

/-- **An access's scalar is bounded below its sign bit**: for every access that `Kernel.accOf`
reads, its scalar's bound is at most `2 ^ (w - 1)` at its width `w` (`Kernel.countBound_le`). -/
theorem Kernel.accOf_bound {P : Program} {fn : Func} {fuel : Nat} {ctx : List Summary}
    {gs : List (List Summary × SVal)} {st inv : Bool} {t : Ty} {sp : Nat} {al : Option Nat}
    {p : SVal} {e : Kernel.FootBuf} {s : Kernel.FootScalar}
    (h : Kernel.accOf P fn fuel ctx gs st inv t sp al p = some (e, s)) :
    s.bound ≤ 2 ^ (s.width - 1) := by
  unfold Kernel.accOf at h
  simp only [Option.bind_eq_bind, Option.bind_eq_some_iff, Option.guard_eq_some'] at h
  obtain ⟨a, -, -, -, nd, -, hm⟩ := h
  split at hm
  · split at hm
    · simp only [Option.bind_eq_some_iff, Option.guard_eq_some', Option.some.injEq,
        Prod.mk.injEq] at hm
      obtain ⟨-, -, -, -, -, -, -, -, -, -, i, -, x, -, y, -, -, rfl⟩ := hm
      exact Kernel.countBound_le _ _
    · cases hm
  · cases hm

/-- **An effect's scalar is bounded below its sign bit**: for every effect whose access
`Kernel.effAcc` reads as a buffer's (`some (some (e, s))`), `s`'s bound is at most
`2 ^ (w - 1)` at its width `w`: the access is `Kernel.accOf`'s (`Kernel.accOf_bound`); a copy's
load has no scalar. -/
theorem Kernel.effAcc_bound {P : Program} {fn : Func} {fuel : Nat} {ctx : List Summary}
    {gs : List (List Summary × SVal)} {x : SEff} {e : Kernel.FootBuf} {s : Kernel.FootScalar}
    (h : Kernel.effAcc P fn fuel ctx gs x = some (some (e, s))) :
    s.bound ≤ 2 ^ (s.width - 1) := by
  unfold Kernel.effAcc at h
  split at h
  · split at h
    · split at h
      · split at h
        · cases h
        · cases h
      · cases h
    · split at h
      · obtain ⟨a, ha, he⟩ := Option.map_eq_some_iff.1 h
        cases he
        exact Kernel.accOf_bound ha
      · cases h
  · split at h
    · obtain ⟨a, ha, he⟩ := Option.map_eq_some_iff.1 h
      cases he
      exact Kernel.accOf_bound ha
    · cases h
  · cases h

/-- **Each result of a `mapM` in `Option` is a result of one element**: for every function `f`
to `Option`, list `l` and list `bs` that `l.mapM f` gives, every `b` of `bs` is `f a` for an
`a` of `l`. -/
theorem Kernel.mem_of_mapM {α β : Type} {f : α → Option β} {l : List α} {bs : List β}
    (h : l.mapM f = some bs) : ∀ b ∈ bs, ∃ a ∈ l, f a = some b := by
  have h2 := List.mapM_eq_some_iff_forall₂.1 h
  clear h
  induction h2 with
  | nil => intro b hb; cases hb
  | cons hab _ ih =>
    intro b hb
    rcases List.mem_cons.1 hb with rfl | hb
    · exact ⟨_, List.mem_cons_self, hab⟩
    · obtain ⟨a, ha, hr⟩ := ih b hb
      exact ⟨a, List.mem_cons_of_mem _ ha, hr⟩

/-- **A path's scalars are bounded below their sign bits**: for every program, kernel, fuel,
summaries before, conditions and path whose accesses `Kernel.pathAccs` reads, each access's
scalar has bound at most `2 ^ (w - 1)` at its width `w`, by `Kernel.effAcc_bound` at each
block's effects. -/
theorem Kernel.pathAccs_bound {P : Program} {fn : Func} {fuel : Nat} :
    ∀ {pre : List Summary} {gs : List (List Summary × SVal)}
      {ps : List (Nat × List Cond × Summary)} {accs : List (Kernel.FootBuf × Kernel.FootScalar)},
      Kernel.pathAccs P fn fuel pre gs ps = some accs →
      ∀ a ∈ accs, a.2.bound ≤ 2 ^ (a.2.width - 1)
  | _, _, [], _, h => by
    rw [Kernel.pathAccs] at h
    cases h
    simp
  | pre, gs, (l, ds, S) :: rest, accs, h => by
    rw [Kernel.pathAccs] at h
    split_ifs at h with hc
    · obtain ⟨here, hh, h⟩ := Option.bind_eq_some_iff.1 h
      obtain ⟨more, hm, h⟩ := Option.bind_eq_some_iff.1 h
      cases h
      intro a ha
      rcases List.mem_append.1 ha with ha | ha
      · rw [List.mem_filterMap] at ha
        obtain ⟨o, ho, rfl⟩ := ha
        obtain ⟨x, -, hx⟩ := Kernel.mem_of_mapM hh _ ho
        exact Kernel.effAcc_bound hx
      · exact Kernel.pathAccs_bound hm a ha

/-- **A footprint's scalars are bounded below their sign bits**: for every program `P`, kernel
`fn`, list of paths and footprint `F` that `Kernel.footOf P fn paths` gives, every scalar of `F`
has bound at most `2 ^ (w - 1)` at its width `w`: its scalars are its paths' accesses'
(`Kernel.footOf_some`, `Kernel.pathAccs_bound`). So a scalar's argument below its bound
(`Kernel.Foot.Pre`'s field `scalars`) is below its sign bit, the premise on the count of
`Kernel.guardCount_lt`. -/
theorem Kernel.footOf_bound {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot}
    (hF : Kernel.footOf P fn paths = some F) : ∀ s ∈ F.scalars, s.bound ≤ 2 ^ (s.width - 1) := by
  obtain ⟨accs, h1, -, h3, -⟩ := Kernel.footOf_some hF
  intro s hs
  rw [h3, List.mem_eraseDups, List.mem_map] at hs
  obtain ⟨a, ha, rfl⟩ := hs
  obtain ⟨xs, hxs, ha'⟩ := List.mem_flatten.1 ha
  obtain ⟨p, -, hp⟩ := Kernel.mem_of_mapM h1 xs hxs
  exact Kernel.pathAccs_bound hp a ha'


/-- **A guard taken as true bounds the thread's number by its count's argument**, for every
program `P`, kernel `fn`, list of paths, footprint `F` that `Kernel.footOf P fn paths` gives,
launch `L` of its launch test, arguments `args` and memory `m` of its caller's side
(`Kernel.Foot.Pre`), thread number `n` below the launch's thread count, and the operand `y`,
key `k`, condition `c`, path and prefixes of `Kernel.guardCount_lt`, with `c` true at the entry
valuation of its block: if the guard's count `q` of width `w` is a scalar of `F` and in `V` the
register of every scalar's parameter holds the scalar's argument (`Kernel.Foot.Pre.scalar_regs`,
the start frame's), then `n` is below `q`'s argument (`Kernel.wordArg`). The argument is below the
scalar's bound (`Kernel.Foot.Pre`'s field `scalars`), so below its sign bit
(`Kernel.footOf_bound`). It is the premise on the index of `Kernel.Foot.Pre.gep_eq`. -/
theorem Kernel.Foot.Pre.guard_lt {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} {n : Nat} (hF : Kernel.footOf P fn paths = some F)
    (hL : F.launch L = true) (hPre : F.Pre fn P.layout args m)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {ps ps₁ ps₂ : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (h₁ : ps₁ <+: ps) (h₂ : ps₂ <+: ps)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n)
    {k : Nat ⊕ (Nat × SVal)} {y : SVal}
    (hy : Kernel.isGidx P fn fuel (((l, ds, S) :: ps₂).map (·.2.2)).reverse y = true)
    (hky : Kernel.keyOf fuel (((l, ds, S) :: ps₂).map (·.2.2)).reverse y = some k)
    {c : SVal} {q w : Nat}
    (hg : Kernel.guardCount fn fuel k ((((l, ds, S) :: ps₁).map (·.2.2)).reverse, c) =
      some (q, w))
    (hc : c.eval (V.lastWith false l S ps₁).1
      (vals (V.lastWith false l S ps₁).1 (V.lastWith false l S ps₁).2.2.nodes) =
        .ok (.bits 1 1))
    {b : Nat} (hs : (⟨q, w, b⟩ : Kernel.FootScalar) ∈ F.scalars)
    (hr : ∀ s ∈ F.scalars, ∀ r, Kernel.paramOf fn r = some s.param →
      ∃ v : BitVec s.width, args[s.param]? = some (.bits s.width v) ∧ v.toNat < s.bound ∧
        V.regs r = some (.bits s.width v)) :
    n < Kernel.wordArg args q := by
  obtain ⟨v, hv, hvb⟩ : ∃ v : BitVec w, args[q]? = some (.bits w v) ∧ v.toNat < b :=
    hPre.scalars _ hs
  have hb : v.toNat < 2 ^ (w - 1) := Nat.lt_of_lt_of_le hvb (Kernel.footOf_bound hF _ hs)
  have h := Kernel.guardCount_lt hF hL hn hx h₁ h₂ hP hfn hE hy hky hg hc (cv := v)
    (fun r hq => by
      obtain ⟨v', hv', -, hreg⟩ := hr _ hs r hq
      rw [hv] at hv'
      cases hv'
      exact hreg) hb
  simp only [Kernel.wordArg, hv]
  exact h

/-- **An `icmp` word with bit 0 set is the `i1` true**: for every layout, memory, predicate,
type and operands, a word that `icmpV` gives (`Val.ofBool` of the comparison, the one word it
gives) whose bit 0 is set is `.bits 1 1`. -/
theorem Kernel.icmpV_true {l : Layout} {m : Mem} {p : ICmp} {t : Ty} {x y : Val} {w : Nat}
    {b : BitVec w} (h : icmpV l m p t x y = .ok (.bits w b)) (hb : b.getLsbD 0 = true) :
    Val.bits w b = .bits 1 1 := by
  have hof : ∀ z : Bool, Val.ofBool z = .bits w b → Val.bits w b = .bits 1 1 := by
    intro z hz
    simp only [Val.ofBool] at hz
    cases hz
    cases z <;> simp_all
  unfold icmpV lanes2 at h
  split at h
  · split at h
    · simp only [Functor.map, Except.map] at h
      split at h <;> cases h
    · cases h
  · dsimp only [strict2] at h
    split at h
    · cases h
    · cases h
    · cases h
    · cases h
    · split at h
      · split at h
        · exact hof _ (Except.ok.inj h)
        · cases h
      · simp only [bind, Except.bind, pure, Except.pure] at h
        split at h
        · cases h
        · split at h
          · cases h
          · exact hof _ (Except.ok.inj h)
      · cases h


/-- **The condition an exit takes as true to its destination has bit 0 set**: for every exit
`x`, block `n` and condition `c` that `Kernel.taken x (some n)` gives (a branch or `phi` exit whose
true destination is `n` and its false one another block), if `x` goes to `n` at a valuation and
node values (`Exit.dest`), then `c` evaluates there to a word whose bit 0 is set: a clear bit 0
goes to the false destination. -/
theorem Kernel.taken_dest {x : Exit} {n : Nat} {c : SVal} {V : Valuation}
    {vs : List (Except Fault Val)} (ht : Kernel.taken x (some n) = some c)
    (hd : x.dest V vs = some n) :
    ∃ w b, c.eval V vs = .ok (.bits w b) ∧ b.getLsbD 0 = true := by
  cases x with
  | cond c' d e =>
    simp only [Kernel.taken] at ht
    split at ht
    · rename_i hnd
      cases ht
      simp only [Exit.dest, Exit.target] at hd
      split at hd
      · rename_i w b hc
        refine ⟨w, b, hc, ?_⟩
        by_contra hl
        simp only [hl, ↓reduceIte, Option.some.injEq] at hd
        omega
      · cases hd
    · cases ht
  | phi c' d e =>
    simp only [Kernel.taken] at ht
    split at ht
    · rename_i hnd
      cases ht
      simp only [Exit.dest] at hd
      split at hd
      · rename_i w b hc
        refine ⟨w, b, hc, ?_⟩
        by_contra hl
        simp only [hl, ↓reduceIte, Option.some.injEq] at hd
        omega
      · cases hd
    · cases ht
  | br d => simp [Kernel.taken] at ht
  | ret => simp [Kernel.taken] at ht

/-- **A guard's condition with bit 0 set is true**, along a path whose blocks exit without
`phi`s: for a condition `c` of the last block of `(l, ds, S) :: ps` that `Kernel.guardCount` reads
(an `icmp slt`), if `c` evaluates at that block's entry valuation and node values
(`Valuation.lastWith false`) to a word whose bit 0 is set, it evaluates to `.bits 1 1`
(`Kernel.nodeOf_lastWith`, `Kernel.icmpV_true`): the premise on the condition of
`Kernel.guardCount_lt`. -/
theorem Kernel.guardCount_true {fn : Func} {fuel : Nat} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {ps : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    {k : Nat ⊕ (Nat × SVal)} {c : SVal} {q w : Nat}
    (hg : Kernel.guardCount fn fuel k ((((l, ds, S) :: ps).map (·.2.2)).reverse, c) =
      some (q, w))
    {w₀ : Nat} {b₀ : BitVec w₀}
    (hc : c.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) =
        .ok (.bits w₀ b₀))
    (hl : b₀.getLsbD 0 = true) :
    c.eval (V.lastWith false l S ps).1
      (vals (V.lastWith false l S ps).1 (V.lastWith false l S ps).2.2.nodes) =
        .ok (.bits 1 1) := by
  unfold Kernel.guardCount at hg
  dsimp only at hg
  split at hg
  · rename_i ctx₁ w₁ x b hnd
    obtain ⟨qs₁, j₁, hq₁, hc₁, hv₁⟩ := Kernel.nodeOf_lastWith hx hnd hc
    obtain ⟨xv, bv, -, -, hcmp⟩ := SNode.eval_icmp_ok hv₁
    rw [hc, Kernel.icmpV_true hcmp hl]
  · cases hg

/-- **A guard on the path a run takes bounds the thread's number by its count's argument**: for
the footprint, caller, thread, path, prefixes, operand, key and guard of
`Kernel.Foot.Pre.guard_lt`, if the guard's condition `c` is the one the last block of
`(l, ds, S) :: ps₁` takes as true to block `l'` (`Kernel.taken`) and that block's exit goes to `l'`
at its entry valuation (`Exit.dest`, the step of a run that follows the path there), then `n` is
below the count's argument: `c` has bit 0 set (`Kernel.taken_dest`), so is true
(`Kernel.guardCount_true`). -/
theorem Kernel.Foot.Pre.taken_lt {P : Program} {fn : Func}
    {paths : List (List (Nat × List Cond × Summary))} {F : Kernel.Foot} {L : Launch}
    {args : List Val} {m : Mem} {n : Nat} (hF : Kernel.footOf P fn paths = some F)
    (hL : F.launch L = true) (hPre : F.Pre fn P.layout args m)
    (hn : n < volume L.grid * volume L.block) {fuel : Nat} {V : Valuation} {l : Nat}
    {ds : List Cond} {S : Summary} {ps ps₁ ps₂ : List (Nat × List Cond × Summary)}
    (hx : ∀ b ∈ (l, ds, S) :: ps, ∀ x d e, b.2.2.exit ≠ .phi x d e)
    (h₁ : ps₁ <+: ps) (h₂ : ps₂ <+: ps)
    (hP : V.ctx.prog = P) (hfn : V.fn = fn) (hE : V.ctx.env = L.env n)
    {k : Nat ⊕ (Nat × SVal)} {y : SVal}
    (hy : Kernel.isGidx P fn fuel (((l, ds, S) :: ps₂).map (·.2.2)).reverse y = true)
    (hky : Kernel.keyOf fuel (((l, ds, S) :: ps₂).map (·.2.2)).reverse y = some k)
    {c : SVal} {q w : Nat}
    (hg : Kernel.guardCount fn fuel k ((((l, ds, S) :: ps₁).map (·.2.2)).reverse, c) =
      some (q, w))
    {l' : Nat} (ht : Kernel.taken (V.lastWith false l S ps₁).2.2.exit (some l') = some c)
    (hd : (V.lastWith false l S ps₁).2.2.exit.dest (V.lastWith false l S ps₁).1
      (vals (V.lastWith false l S ps₁).1 (V.lastWith false l S ps₁).2.2.nodes) = some l')
    {b : Nat} (hs : (⟨q, w, b⟩ : Kernel.FootScalar) ∈ F.scalars)
    (hr : ∀ s ∈ F.scalars, ∀ r, Kernel.paramOf fn r = some s.param →
      ∃ v : BitVec s.width, args[s.param]? = some (.bits s.width v) ∧ v.toNat < s.bound ∧
        V.regs r = some (.bits s.width v)) :
    n < Kernel.wordArg args q := by
  have hx₁ : ∀ b ∈ (l, ds, S) :: ps₁, ∀ x d e, b.2.2.exit ≠ .phi x d e := fun b hb =>
    hx b (by
      rcases List.mem_cons.1 hb with h | h
      · exact h ▸ List.mem_cons_self
      · exact List.mem_cons_of_mem _ (h₁.subset h))
  obtain ⟨w₀, b₀, hc, hl⟩ := Kernel.taken_dest ht hd
  exact Kernel.Foot.Pre.guard_lt hF hL hPre hn hx h₁ h₂ hP hfn hE hy hky hg
    (Kernel.guardCount_true hx₁ hg hc hl) hs hr

/-- **What an access of a footprint is made of**: for every access that `Kernel.accOf` reads
as buffer `e` and scalar `s`, the access has an alignment `a` in space 0 or 1; its pointer is the
`getelementptr` node of statement `gpc` of block `glbl` (`Kernel.nodeOf`), a `getelementptr` of a
`src` element on a pointer of the access's space, whose size is the access type's store size, a
multiple of `a`; its base is a buffer's parameter, `e`'s (`Kernel.bufParam`); its index has key
`k` and truncation width `tw` (`Kernel.indexKey`); a guard of `gs` bounds key `k` by `s`'s
parameter at `s`'s width (`Kernel.guardCount`); and `e`'s extent is that parameter's value times
the store size, at space `sp`, alignment `a`, written for a store, with `s`'s bound
`Kernel.countBound` at `tw`. The premises of `Kernel.Foot.Pre.gep_node` and
`Kernel.Foot.Pre.taken_lt` at the access, but for the index's and the base's values. -/
theorem Kernel.accOf_some {P : Program} {fn : Func} {fuel : Nat} {ctx : List Summary}
    {gs : List (List Summary × SVal)} {st inv : Bool} {t : Ty} {sp : Nat} {al : Option Nat}
    {p : SVal} {e : Kernel.FootBuf} {s : Kernel.FootScalar}
    (h : Kernel.accOf P fn fuel ctx gs st inv t sp al p = some (e, s)) :
    ∃ a ctx₁ glbl gpc base idx res fl src pv ix md k tw,
      al = some a ∧ (sp = 0 ∨ sp = 1) ∧
      Kernel.nodeOf fuel ctx p = some (ctx₁, .gep glbl gpc base idx) ∧
      fn.stmtAt glbl gpc = some ⟨res, .gep fl src (.mk (.ptr sp) pv) ix, md⟩ ∧
      0 < P.layout.stored t ∧ P.layout.size src = P.layout.stored t ∧
      P.layout.stored t % a = 0 ∧ Kernel.bufParam fn fuel ctx₁ base = some e.param ∧
      Kernel.indexKey P fn fuel ctx₁ idx = some (k, tw) ∧
      gs.findSome? (Kernel.guardCount fn fuel k) = some (s.param, s.width) ∧
      e.extent = .mul (.word s.param) (.const (P.layout.stored t)) ∧ e.space = sp ∧
      e.align = a ∧ e.writes = st ∧ s.bound = Kernel.countBound s.width tw := by
  unfold Kernel.accOf at h
  simp only [Option.bind_eq_bind, Option.bind_eq_some_iff, Option.guard_eq_some'] at h
  obtain ⟨a, ha, -, hsp, nd, hnd, hm⟩ := h
  split at hm
  · split at hm
    · rename_i _ glbl gpc base idx hg _ res fl src gsp pv ix md hst
      simp only [Option.bind_eq_some_iff, Option.guard_eq_some', Option.some.injEq,
        Prod.mk.injEq] at hm
      obtain ⟨-, rfl, -, h0, -, -, -, hsz, -, hal, i, hi, x, hx, y, hy, rfl, rfl⟩ := hm
      refine ⟨a, nd.1, glbl, gpc, base, idx, res, fl, src, pv, ix, md, x.1, x.2, ha, hsp, ?_, hst,
        h0, hsz, hal, hi, by rw [hx], hy, rfl, rfl, rfl, rfl, rfl⟩
      rw [hnd, ← hg]
    · cases hm
  · cases hm

/-- **An effect's access is bounded by a guard of its context**: for every effect whose access
`Kernel.effAcc` reads as a buffer's (`some (some (e, s))`), some guard `g` of `gs` bounds some
key by `s`'s parameter at `s`'s width (`Kernel.guardCount`): the access is `Kernel.accOf`'s, whose
guard is the first of `gs` that `Kernel.guardCount` reads at the index's key
(`Kernel.accOf_some`); a copy's load has no access. -/
theorem Kernel.effAcc_guard {P : Program} {fn : Func} {fuel : Nat} {ctx : List Summary}
    {gs : List (List Summary × SVal)} {x : SEff} {e : Kernel.FootBuf} {s : Kernel.FootScalar}
    (h : Kernel.effAcc P fn fuel ctx gs x = some (some (e, s))) :
    ∃ g ∈ gs, ∃ k, Kernel.guardCount fn fuel k g = some (s.param, s.width) := by
  have hacc : ∀ {st inv t sp al p},
      Kernel.accOf P fn fuel ctx gs st inv t sp al p = some (e, s) →
      ∃ g ∈ gs, ∃ k, Kernel.guardCount fn fuel k g = some (s.param, s.width) := by
    intro st inv t sp al p ha
    obtain ⟨_, -, -, -, -, -, -, -, -, -, -, -, k, -, -, -, -, -, -, -, -, -, -, hg, -⟩ :=
      Kernel.accOf_some ha
    obtain ⟨g, hg1, hg2⟩ := List.exists_of_findSome?_eq_some hg
    exact ⟨g, hg1, k, hg2⟩
  unfold Kernel.effAcc at h
  split at h
  · split at h
    · split at h
      · split at h
        · cases h
        · cases h
      · cases h
    · split at h
      · obtain ⟨a, ha, he⟩ := Option.map_eq_some_iff.1 h
        cases he
        exact hacc ha
      · cases h
  · split at h
    · obtain ⟨a, ha, he⟩ := Option.map_eq_some_iff.1 h
      cases he
      exact hacc ha
    · cases h
  · cases h

/-- **A path's accesses are bounded by guards it takes**: for every program, kernel, fuel,
summaries `pre` before (the latest first), guards `gs` and path `ps` whose accesses `accs`
`Kernel.pathAccs` reads, each access's scalar is a guard's count (`Kernel.guardCount` at some
key gives its parameter and width), the guard being one of `gs` or the condition some block `x`
of the path takes to the block `y` after it (`Kernel.taken`), in the context of `x` and the
blocks before it, the latest first, then `pre`. So at `Kernel.footOf`'s start (`pre` and `gs`
empty) every access's guard is a condition its path takes, the premise `ht` of
`Kernel.Foot.Pre.taken_lt` at the block `x`, with `Kernel.effAcc_guard` at each block's effects.
-/
theorem Kernel.pathAccs_guard {P : Program} {fn : Func} {fuel : Nat} :
    ∀ {pre : List Summary} {gs : List (List Summary × SVal)}
      {ps : List (Nat × List Cond × Summary)} {accs : List (Kernel.FootBuf × Kernel.FootScalar)},
      Kernel.pathAccs P fn fuel pre gs ps = some accs →
      ∀ a ∈ accs, ∃ g k, Kernel.guardCount fn fuel k g = some (a.2.param, a.2.width) ∧
        (g ∈ gs ∨ ∃ ps₁ x y ps₂ c, ps = ps₁ ++ x :: y :: ps₂ ∧
          Kernel.taken x.2.2.exit (some y.1) = some c ∧
          g = (x.2.2 :: ((ps₁.map (·.2.2)).reverse ++ pre), c))
  | _, _, [], _, h => by
    rw [Kernel.pathAccs] at h
    cases h
    simp
  | pre, gs, (l, ds, S) :: rest, accs, h => by
    rw [Kernel.pathAccs] at h
    split_ifs at h with hc
    · obtain ⟨here, hh, h⟩ := Option.bind_eq_some_iff.1 h
      obtain ⟨more, hm, h⟩ := Option.bind_eq_some_iff.1 h
      cases h
      intro a ha
      rcases List.mem_append.1 ha with ha | ha
      · rw [List.mem_filterMap] at ha
        obtain ⟨o, ho, rfl⟩ := ha
        obtain ⟨x, -, hx⟩ := Kernel.mem_of_mapM hh _ ho
        obtain ⟨g, hg, k, hk⟩ := Kernel.effAcc_guard hx
        exact ⟨g, k, hk, .inl hg⟩
      · obtain ⟨g, k, hk, hg⟩ := Kernel.pathAccs_guard hm a ha
        refine ⟨g, k, hk, ?_⟩
        rcases hg with hg | ⟨ps₁, x, y, ps₂, c, hps, hx, rfl⟩
        · rcases List.mem_append.1 hg with hg | hg
          · exact .inl hg
          · right
            cases rest with
            | nil =>
              have hn : Kernel.taken S.exit none = none := by cases S.exit <;> rfl
              simp [hn] at hg
            | cons y ps₂ =>
              simp only [List.head?_cons, Option.map_some, Option.mem_toList,
                Option.map_eq_some_iff] at hg
              obtain ⟨c, hc', rfl⟩ := hg
              exact ⟨[], (l, ds, S), y, ps₂, c, rfl, hc', by simp⟩
        · right
          refine ⟨(l, ds, S) :: ps₁, x, y, ps₂, c, by rw [hps]; rfl, hx, by simp⟩

/-- **A walk goes on to each next block**: for every flag `c`, valuation `V`, path
`(l, ds, S) :: (ps₁ ++ y :: ps₂)` that is a `WalkWith c` from `V`, the exit of the last block of
`(l, ds, S) :: ps₁` at its entry valuation (`Valuation.lastWith c`) goes to `y`'s label
(`Exit.dest`): the premise `hd` of `Sym.Kernel.Foot.Pre.taken_lt` on a walk. -/
theorem WalkWith.dest_lastWith {c : Bool} {y : Nat × List Cond × Summary}
    {ps₂ : List (Nat × List Cond × Summary)} :
    ∀ {V : Valuation} {l : Nat} {ds : List Cond} {S : Summary}
      {ps₁ : List (Nat × List Cond × Summary)},
      WalkWith c V ((l, ds, S) :: (ps₁ ++ y :: ps₂)) →
      (V.lastWith c l S ps₁).2.2.exit.dest (V.lastWith c l S ps₁).1
        (vals (V.lastWith c l S ps₁).1 (V.lastWith c l S ps₁).2.2.nodes) = some y.1
  | _, _, _, _, [], h => by
    obtain ⟨l', ds', S'⟩ := y
    exact h.2.1
  | V, l, _, S, (l', ds', S') :: ps₁, h =>
    WalkWith.dest_lastWith (V := V.intoWith c l S) (l := l') (ds := ds') (S := S') (ps₁ := ps₁)
      h.2.2

/-- **The block a path's guard is taken at, on a walk**: for every flag `c`, valuation `V`, path
`(l, ds, S) :: ps` that is a `WalkWith c` from `V` and split `ps₁ ++ x :: y :: ps₂` of it (the
form `Sym.Kernel.pathAccs_guard` gives for a guard the path takes), some prefix `qs` of `ps`
ends at `x`: the last block of `(l, ds, S) :: qs` (`Valuation.lastWith c`) has `x`'s summary,
its blocks' summaries, the latest first, are `x`'s and then those of `ps₁`, and its exit at its
entry valuation goes to `y`'s label (`Sym.WalkWith.dest_lastWith`). These are the premises
`h₁`, `ht` (from `Kernel.taken` at `x`'s exit), `hd` and the guard's context in `hg` of
`Sym.Kernel.Foot.Pre.taken_lt`. -/
theorem WalkWith.taken_at {c : Bool} {V : Valuation} {l : Nat} {ds : List Cond} {S : Summary}
    {ps ps₁ ps₂ : List (Nat × List Cond × Summary)} {x y : Nat × List Cond × Summary}
    (hw : WalkWith c V ((l, ds, S) :: ps)) (hs : (l, ds, S) :: ps = ps₁ ++ x :: y :: ps₂) :
    ∃ qs, qs <+: ps ∧ (V.lastWith c l S qs).2.2 = x.2.2 ∧
      (((l, ds, S) :: qs).map (·.2.2)).reverse = x.2.2 :: (ps₁.map (·.2.2)).reverse ∧
      (V.lastWith c l S qs).2.2.exit.dest (V.lastWith c l S qs).1
        (vals (V.lastWith c l S qs).1 (V.lastWith c l S qs).2.2.nodes) = some y.1 := by
  obtain ⟨lx, dx, Sx⟩ := x
  cases ps₁ with
  | nil =>
    simp only [List.nil_append, List.cons.injEq] at hs
    obtain ⟨hx, rfl⟩ := hs
    simp only [Prod.mk.injEq] at hx
    obtain ⟨rfl, rfl, rfl⟩ := hx
    exact ⟨[], List.nil_prefix, rfl, rfl, WalkWith.dest_lastWith (ps₁ := []) hw⟩
  | cons a r =>
    simp only [List.cons_append, List.cons.injEq] at hs
    obtain ⟨rfl, rfl⟩ := hs
    have e : (r ++ [(lx, dx, Sx)]) ++ y :: ps₂ = r ++ (lx, dx, Sx) :: y :: ps₂ := by simp
    rw [← e] at hw
    refine ⟨r ++ [(lx, dx, Sx)], ⟨y :: ps₂, e⟩, ?_, by simp, WalkWith.dest_lastWith hw⟩
    rw [Valuation.lastWith_append]
    rfl

/-- **A thread starts in its kernel**: for every kernel `fn`, values `ws` and thread `t` that
`Thread.start` gives, `t` has one frame `f`, of `fn`, at statement 0. -/
theorem Thread.start_fn {fn : Func} {ws : List Val} {t : Thread}
    (h : Thread.start fn ws = .ok t) : ∃ f, t.frames = [f] ∧ f.fn = fn ∧ f.pc = 0 := by
  unfold Thread.start at h
  cases hb : fn.blocks[0]? with
  | none => rw [hb] at h; cases h
  | some e =>
    rw [hb] at h
    cases h
    exact ⟨_, rfl, rfl, rfl⟩

/-- **Each thread of a start runs the kernel**: for every program, kernel `fn` that is the
program's entry of its name, launch, argument values, memory, address choice and oracle whose
`Grid.start` gives grid `g`, each thread `k` of `g` runs with one frame `f`, of `fn`, at
statement 0 (`Sym.Kernel.start_args_at`, `Sym.Thread.start_fn`). -/
theorem Kernel.start_frame_fn {prog : Program} {fn : Func} {L : Launch} {args : List Val}
    {m : Mem} {ch : Nat → Nat} {oracle : Nat → Nat → Nat} {g : Grid} {c : Nat → Ctx}
    (h : Grid.start prog fn L args m ch oracle = .ok (g, c))
    (hfn : prog.entry fn.name = some fn := by rfl) :
    ∀ k < g.threads.size, ∃ t f, g.threads[k]? = some (.run t) ∧ t.frames = [f] ∧ f.fn = fn ∧
      f.pc = 0 := by
  intro k hk
  obtain ⟨m₁, m₂, ws, t, -, -, ht, hg⟩ :=
    Kernel.start_args_at (R := fun _ => True) (fun _ _ => trivial) trivial h hfn k hk
  obtain ⟨f, hf, hfn', hpc⟩ := Thread.start_fn ht
  exact ⟨t, f, hg, hf, hfn', hpc⟩

end MojoProof.Sym
