import MojoProof.Kernels.FootRaw
import MojoProof.Kernels.FootSafe
import MojoProof.Sym.Ops

/-!
# `Kernel.Rets` from one fact per path: it returns, or the run parts from it

`Kernel.Rets` (MojoProof/Kernels/FootRaw.lean) asks of each thread a path of the list that is a
`Ret` to `Elem` after one more thread. Here the path is found by the tree check
(`Kernel.treeOk`, MojoProof/Kernels/FootSafe.lean) from one fact about each path of the list,
proved at each thread's entry valuation on its own: the path is a `Ret` to `Elem` after one more
thread, or the run parts from it (`Kernel.Parts`).

* `Kernel.Parts contract V p`: along `p` from `V`, the conditions of each block hold at its entry
  valuation until a block whose exit does not continue to the next block (`Exit.dest` is not
  `some` of the next block's label: another label, or `none`, as at a `ret`). A path of one block
  or none never parts.
* `Kernel.Parts.here`, `Kernel.Parts.later`: its two cases, the first block's exit going to a
  label `d` that is not the second block's, or to the second block with the rest parting from
  the next block's entry valuation.
* `Kernel.Parts.guard`, `WalkWith.not_parts`: a path the run parts from meets its guard
  (`PathGuard`), and is no walk (`WalkWith`).
* `RetWith.of_parts`: for every list that `Kernel.treeOk` accepts, each path a `RetWith` to `Q` or
  parting from `V` gives a path of the list that is a `RetWith` to `Q`: the tree check's path
  (`Kernel.treeOk_sound`) is a walk, so it is not one the run parts from.
* `Kernel.rets_of_parts`: `Kernel.Rets` from the tree check and, at every thread's entry, each
  path a `Ret` to `Elem` after one more thread or parting from the entry valuation.
* `Kernel.rets_of_bufs`: the same for a kernel with two input buffers and an output buffer, the
  facts asked at the threads' memories with the buffers, the inputs and the fits.
* `mojo_part`: the tactic that proves the facts, a goal `∀ p ∈ paths, Ret V (Elem …) p ∨
  Kernel.Parts c V p` or one path's `Ret V (Elem …) p ∨ Kernel.Parts c V p`. For each path, it
  proves the conditions and follows the exits of its blocks, as mojo_obl does, in strict mode,
  until an exit goes to a label other than the next block's (`Kernel.Parts.here`, `.later`);
  for a path whose exits all go on to its last block, the `Ret` by mojo_ret's proof of one path
  (`Ops.onePath`), the goals it cannot prove left open. A path whose obligations or exits fail
  fails the tactic, unless an exit's comparison was decided neither way: then the whole goal is
  split on the comparison (`Decidable.byCases`, the case's hypothesis with its numerals
  evaluated, `Obl.litify`), two splits deep. The proofs of a block's conditions and exit at one
  valuation are kept for the other paths through it (`Part.Memo`).

The facts are about one path each, with no index: the thread's taken path is the one of the list
that returns, which the tree check finds. Nothing here is trusted. The instances are the vector
add of Triton with blocks of 128 (tests/triton/vadd_b128.ll) and its adds with `other`
(tests/triton/vadd_other_f32.ll, vadd_other_f16.ll, vadd_other_bf16.ll): each file's facts by one
`mojo_add_parts` command (MojoProof/Kernels/FootSum.lean, by `mojo_part`), which `vadd128_rets`
and `Kernel.Foot.sound_add` read (MojoProofTest/TritonFoot.lean, TritonOther.lean).
-/

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem

/-- **The run parts from a path**, with or without `fmul contract`, from valuation `V` at its
first block's entry: the conditions of the first block hold at `V`, and its exit does not
continue to the second block (`Exit.dest` is not `some` of the second block's label: another
label, or `none`, as at a `ret`), or the rest of the path parts from the second block's entry
valuation (`Valuation.intoWith contract`). False of a path of one block or none: a path the run
parts from has a block after the one it leaves. -/
def Kernel.Parts (contract : Bool) (V : Valuation) : List (Nat × List Cond × Summary) → Prop
  | [] => False
  | [_] => False
  | (l, ds, S) :: (l', ds', S') :: ps => (∀ d ∈ ds, d.Holds V (vals V S.nodes)) ∧
      (S.exit.dest V (vals V S.nodes) ≠ some l' ∨
        Kernel.Parts contract (V.intoWith contract l S) ((l', ds', S') :: ps))

/-- **The run parts at the first block**, for every flag, valuation and path of at least two
blocks: the first block's conditions hold at `V` and its exit goes to a label `d` other than the
second block's. -/
theorem Kernel.Parts.here {c : Bool} {V : Valuation} {l l' : Nat} {ds ds' : List Cond}
    {S S' : Summary} {ps : List (Nat × List Cond × Summary)} {d : Nat}
    (h1 : ∀ x ∈ ds, x.Holds V (vals V S.nodes)) (hd : S.exit.dest V (vals V S.nodes) = some d)
    (hne : d ≠ l') : Kernel.Parts c V ((l, ds, S) :: (l', ds', S') :: ps) :=
  ⟨h1, .inl fun h => hne (Option.some.inj (hd.symm.trans h))⟩

/-- **The run parts later**, for every flag, valuation and path of at least two blocks: the first
block's conditions hold at `V` and the rest parts from the second block's entry valuation. -/
theorem Kernel.Parts.later {c : Bool} {V : Valuation} {l l' : Nat} {ds ds' : List Cond}
    {S S' : Summary} {ps : List (Nat × List Cond × Summary)}
    (h1 : ∀ x ∈ ds, x.Holds V (vals V S.nodes))
    (h2 : Kernel.Parts c (V.intoWith c l S) ((l', ds', S') :: ps)) :
    Kernel.Parts c V ((l, ds, S) :: (l', ds', S') :: ps) :=
  ⟨h1, .inr h2⟩

/-- **A path the run parts from meets its guard**, for every flag, valuation and path: each block
the run reaches along it has its conditions (`PathGuard`). -/
theorem Kernel.Parts.guard {c : Bool} :
    ∀ {V : Valuation} {p : List (Nat × List Cond × Summary)}, Kernel.Parts c V p →
      PathGuard c V p
  | _, [], h => h.elim
  | _, [(_, _, _)], h => h.elim
  | _, (_, _, _) :: (_, _, _) :: _, ⟨h1, h2⟩ =>
      ⟨h1, fun hd => h2.elim (fun hn => absurd hd hn) Kernel.Parts.guard⟩

/-- **A walk is no path the run parts from**, for every flag, valuation and path: a `WalkWith`
follows each block's exit to the next block's label. -/
theorem WalkWith.not_parts {c : Bool} :
    ∀ {V : Valuation} {p : List (Nat × List Cond × Summary)}, WalkWith c V p →
      Kernel.Parts c V p → False
  | _, [], _, h => h
  | _, [(_, _, _)], _, h => h
  | _, (_, _, _) :: (_, _, _) :: _, ⟨_, hd, hw⟩, ⟨_, h2⟩ =>
      h2.elim (· hd) (WalkWith.not_parts hw)

/-- A `RetWith` is a `WalkWith`, for every flag, valuation, predicate and path. -/
theorem RetWith.walk {c : Bool} {V : Valuation} {Q : Mem → Prop} :
    ∀ {p : List (Nat × List Cond × Summary)}, RetWith c V Q p → WalkWith c V p
  | [], h => h.elim
  | (_, _, _) :: _, h => h.1

/-- **A path to `ret` from one fact per path**, for every flag, list `ps` of paths that
`Kernel.treeOk` accepts, valuation `V` and predicate `Q`: if each path of `ps` is a `RetWith` to
`Q` from `V` or one the run parts from, some path of `ps` is a `RetWith` to `Q`. Every path meets
its guard, so the tree check gives a walk of the list to `ret` (`Kernel.treeOk_sound`), which
the run does not part from (`WalkWith.not_parts`): its fact is the `RetWith`. -/
theorem RetWith.of_parts {c : Bool} {ps : List (List (Nat × List Cond × Summary))}
    (ht : Kernel.treeOk ps = true) {V : Valuation} {Q : Mem → Prop}
    (h : ∀ p ∈ ps, RetWith c V Q p ∨ Kernel.Parts c V p) : ∃ p ∈ ps, RetWith c V Q p := by
  obtain ⟨_, _, _, _, hp, hw, -⟩ := Kernel.treeOk_sound ht fun p hp =>
    (h p hp).elim (fun hR => hR.walk.guard) Kernel.Parts.guard
  exact ⟨_, hp, (h _ hp).resolve_right hw.not_parts⟩

/-- **`Kernel.Rets` from one fact per path**, for every program `prog`, kernel `fn`, launch `L`,
arguments `args`, memory `m`, output block `o`, cells `cell` of `w` bytes, bytes `bs`, list
`paths` that `Kernel.treeOk` accepts and oracle `ω`: if at each thread of the launch, context,
memories and frame that `Kernel.Rets` quantifies, each path of `paths` is a `Ret` from the
frame's entry valuation to `Elem` after one more thread, or one the run parts from
(`Kernel.Parts`) at that valuation, `Kernel.Rets` holds (`RetWith.of_parts`). The premise is one
fact per path, with no index for the thread's path: at vadd_b128.ll, `vadd128_parts` by
`mojo_part` (`vadd128_rets`, MojoProofTest/TritonFoot.lean). -/
theorem Kernel.rets_of_parts {prog : Program} {fn : Func} {L : Launch} {args : List Val}
    {m : Mem} {o w : Nat} {cell : Nat → Nat} {bs : Nat → Option (List MemByte)}
    {paths : List (List (Nat × List Cond × Summary))} {ω : Nat → Nat → Nat}
    (ht : Kernel.treeOk paths = true)
    (h : ∀ k, k < volume L.grid * volume L.block → ∀ c : Ctx, c.prog = prog →
      c.env = L.env k → c.who = ⟨k, k / volume L.block⟩ → c.oracle = ω k →
      ∀ (m₀ m' : Mem) (f : Frame), f.fn = fn → (∀ j v, args[j]? = some v → f.regs j = some v) →
      (∀ q, q ≠ o → ∀ x, m.blocks q = some x → m'.blocks q = some x) →
      (∀ x, m.blocks o = some x → m₀.blocks o = some x) → Elem m₀ o w cell bs k m' →
      ∀ p ∈ paths, Ret (Valuation.entry c 0 m' f) (Elem m₀ o w cell bs (k + 1)) p ∨
        Kernel.Parts false (Valuation.entry c 0 m' f) p) :
    Kernel.Rets prog fn L args m o w cell bs paths ω :=
  fun k hk c hp he hw ho m₀ m' f hf ha hkp h0 hE =>
    RetWith.of_parts ht (h k hk c hp he hw ho m₀ m' f hf ha hkp h0 hE)

/-- **`Kernel.Rets` of a kernel with two input buffers and an output buffer, from one fact per
path at the threads' memories**, for every program `prog`, kernel `fn`, launch `L`, arguments
`args`, memory `m`, blocks `a`, `b` other than the output block `o`, size `size`, alignment `al`,
bound `B`, cells `cell` of `w` bytes, bytes `bs`, list `paths` that `Kernel.treeOk` accepts,
oracle `ω`, layout `l`, element type `t`, encoder `enc`, offsets `off` and tensors `x`, `y`: if
`m`'s blocks `a`, `b` are read-only buffers of `size` bytes at alignment `al` holding `x`, `y`,
its block `o` is a writable one, each of the three has its address plus `size` at most `B`, and
at each thread of the launch, context, memories and frame that `Kernel.Rets` quantifies, with
those facts at the thread's memory, each path of `paths` is a `Ret` to `Elem` after one more
thread or one the run parts from, `Kernel.Rets` holds (`Kernel.rets_of_parts`). At the thread's
memory the blocks other than `o` are `m`'s (`Mem.Buffer.of_block`, `Mem.Holds.of_block`), and
`o` keeps its buffer and fit (`Elem.buffer`, `Elem.fits_addr`). -/
theorem Kernel.rets_of_bufs {prog : Program} {fn : Func} {L : Launch} {args : List Val}
    {m : Mem} {a b o size al w B : Nat} {cell : Nat → Nat} {bs : Nat → Option (List MemByte)}
    {paths : List (List (Nat × List Cond × Summary))} {ω : Nat → Nat → Nat} {l : Layout}
    {α : Type} [TorchLean.Storage α] {s : TorchLean.Shape} {t : Ty} {enc : α → Val}
    {off : TorchLean.Shape.Coord s → Nat} {x y : TorchLean.Tensor α s}
    (ht : Kernel.treeOk paths = true) (hao : a ≠ o) (hbo : b ≠ o)
    (hA : m.Buffer a size al false) (hB : m.Buffer b size al false) (hO : m.Buffer o size al true)
    (hx : m.Holds l a t enc off x) (hy : m.Holds l b t enc off y)
    (hGa : ∃ blk, m.blocks a = some blk ∧ blk.addr + size ≤ B)
    (hGb : ∃ blk, m.blocks b = some blk ∧ blk.addr + size ≤ B)
    (hGo : ∃ blk, m.blocks o = some blk ∧ blk.addr + size ≤ B)
    (h : ∀ k, k < volume L.grid * volume L.block → ∀ c : Ctx, c.prog = prog →
      c.env = L.env k → c.who = ⟨k, k / volume L.block⟩ → c.oracle = ω k →
      ∀ (m₀ m' : Mem) (f : Frame), f.fn = fn → (∀ j v, args[j]? = some v → f.regs j = some v) →
      m'.Buffer a size al false → m'.Buffer b size al false → m'.Buffer o size al true →
      m'.Holds l a t enc off x → m'.Holds l b t enc off y →
      (∃ blk, m'.blocks a = some blk ∧ blk.addr + size ≤ B) →
      (∃ blk, m'.blocks b = some blk ∧ blk.addr + size ≤ B) →
      (∃ blk, m'.blocks o = some blk ∧ blk.addr + size ≤ B) → Elem m₀ o w cell bs k m' →
      ∀ p ∈ paths, Ret (Valuation.entry c 0 m' f) (Elem m₀ o w cell bs (k + 1)) p ∨
        Kernel.Parts false (Valuation.entry c 0 m' f) p) :
    Kernel.Rets prog fn L args m o w cell bs paths ω :=
  Kernel.rets_of_parts ht fun k hk c hp he hw hoc m₀ m' f hf ha hkp h0 hE => by
    have hkA := hkp a hao
    have hkB := hkp b hbo
    obtain ⟨ba, hba, hla⟩ := hGa
    obtain ⟨bb, hbb, hlb⟩ := hGb
    exact h k hk c hp he hw hoc m₀ m' f hf ha (hA.of_block hkA) (hB.of_block hkB)
      (Elem.buffer hE (hO.of_block h0)) (hx.of_block hkA) (hy.of_block hkB)
      ⟨ba, hkA _ hba, hla⟩ ⟨bb, hkB _ hbb, hlb⟩ (Elem.fits_addr hE h0 hGo) hE

namespace Part

open Lean Meta Elab Tactic Obl Ops

/-- The proofs of blocks' conditions (`obls`), by valuation, summary and conditions, and of their
exits (`exitD`: the label and the proof of `Exit.dest`), by valuation and summary, found in
strict mode for one path and read again for the others through the block. -/
structure Memo where
  /-- The memo of the two arrays. -/
  mk ::
  /-- The conditions' proofs. -/
  obls : Array ((Expr × Expr × Expr) × Expr) := #[]
  /-- The exits' labels and proofs. -/
  exits : Array ((Expr × Expr) × (Expr × Expr)) := #[]

/-- The comparison `q` of block `S`'s exit `phi` on `Val.ofBool (decide q)` at `V`, added to
the comparisons decided neither way (`St.undec`), which mojo_obl's `exitD` adds for a `cond`
exit only. -/
def pushPhi (V S : Expr) : M Unit := do
  let x ← kdeep (mkApp (mkConst ``Summary.exit) S) 2
  if let (``Exit.phi, #[c, _, _]) := x.getAppFnArgs then
    let (v, _) ← opnd V S none c
    if let (``Val.ofBool, #[b]) := v.getAppFnArgs then
      if let (``Decidable.decide, #[q, _]) := b.getAppFnArgs then
        modify fun s => { s with undec := s.undec.push q }

/-- **A proof that the run parts from path `ps` at `V`** (`Kernel.Parts`, flag `c?`), `none`
when every exit of the path goes on to the next block's label, up to its last block: each block's
conditions (`obls`) and exit (`exitD`), kept in `r`, then `Kernel.Parts.here` at an exit to
another label and `Kernel.Parts.later` at one to the next block's. Throws at a condition or exit
it cannot prove (in strict mode, every one). -/
partial def parts (r : IO.Ref Memo) (c? : Option Expr) (V ps : Expr) : M (Option Expr) := do
  let c := c?.getD (mkConst ``Bool.false)
  let some (hd, tl) ← kcons ps | throwError "mojo_part: an empty path"
  let (l, rest) ← kpair hd
  let (ds, S) ← kpair rest
  let some (hd', tl') ← kcons tl | return none
  let (l', rest') ← kpair hd'
  let (ds', S') ← kpair rest'
  let h1 ← match (← r.get).obls.find? (·.1 == (V, S, ds)) with
    | some (_, h) => pure h
    | none => do
      let h ← instantiateMVars (← obls V S ds)
      r.modify fun m => { m with obls := m.obls.push ((V, S, ds), h) }
      pure h
  let (d, hd) ← match (← r.get).exits.find? (·.1 == (V, S)) with
    | some (_, e) => pure e
    | none => do
      let (d, h) ← (try exitD V S none catch ex => do pushPhi V S; throw ex)
      let e := (← instantiateMVars d, ← instantiateMVars h)
      r.modify fun m => { m with exits := m.exits.push ((V, S), e) }
      pure e
  let nm := [(`c, c), (`V, V), (`l, l), (`ds, ds), (`S, S), (`l', l'), (`ds', ds'), (`S', S'),
    (`ps, tl')]
  if (← natOf d) != (← natOf l') then
    return some (← use ``Kernel.Parts.here (nm ++ [(`d, d)]) [.kd h1, .kd hd, .dec]).1
  let some h2 ← parts r c? (intoV c? V l S) tl | return none
  return some (← use ``Kernel.Parts.later nm [.kd h1, .kd h2]).1

/-- The parts of a goal `Ret V0 Q p ∨ Kernel.Parts c V0 p` (or `RetWith c V0 Q p` on the left):
the valuation, the predicate, the flag, the path and the two sides. -/
def orOf? (ty : Expr) : Option (Expr × Expr × Option Expr × Expr × Expr × Expr) :=
  match ty.getAppFnArgs with
  | (``Or, #[a, b]) =>
    match retOf? a, b.getAppFnArgs with
    | some (V0, Q, c?), (``Kernel.Parts, #[_, _, p]) => some (V0, Q, c?, p, a, b)
    | _, _ => none
  | _ => none

/-- **Goal `Ret V0 (Elem E K) p ∨ Kernel.Parts c V0 p`**: `Or.inr` of `parts` in strict mode, or,
when every exit of `p` goes on to its last block, `Or.inl` of mojo_ret's proof of the path
(`Ops.onePath`, in the mode the tactic runs in: its goals left open). -/
def pathGoal (r : IO.Ref Memo) (ty : Expr) : M Expr := do
  let some (V0, Q, c?, p, a, b) := orOf? ty
    | throwError "mojo_part: not a Ret ∨ Kernel.Parts goal{indentExpr ty}"
  let (``Elem, #[m₀, out, w, cell, bs, K]) := Q.getAppFnArgs
    | throwError "mojo_part: not a Ret to Elem{indentExpr Q}"
  let strict := (← get).strict
  modify fun st => { st with strict := true }
  let h? ← try parts r c? V0 p finally modify fun st => { st with strict }
  if let some h := h? then return mkApp3 (mkConst ``Or.inr) a b (hint h b)
  let hR ← onePath c? #[m₀, out, w, cell, bs] K V0 p
  return mkApp3 (mkConst ``Or.inl) a b (hint hR a)

/-- **The proof of `∀ p ∈ ps, P p`** for a literal list `ps` of elements of type `α`: each
path's `P p` by `pathGoal`, joined by `List.forall_mem_cons`, and `List.forall_mem_nil` at the
end. -/
partial def listOf (r : IO.Ref Memo) (α P ps : Expr) : M Expr := do
  match ← kcons ps with
  | none => mkAppOptM ``List.forall_mem_nil #[α, P]
  | some (hd, tl) =>
    let h ← pathGoal r (P.beta #[hd]).headBeta
    let t ← listOf r α P tl
    let iff ← mkAppOptM ``List.forall_mem_cons #[α, P, hd, tl]
    mkAppM ``Iff.mpr #[iff, ← mkAppM ``And.intro #[h, t]]

/-- **Goal `∀ p ∈ paths, P p`** for a literal list `paths`, by `listOf`, or one path's goal by
`pathGoal`. -/
def listGoal (r : IO.Ref Memo) (ty : Expr) : M Expr := do
  let .forallE _ α (.forallE _ mem body _) _ := ty | pathGoal r ty
  let some paths := mem.getAppArgs.toList.reverse.find? (!·.hasLooseBVars)
    | throwError "mojo_part: no list of paths"
  if body.hasLooseBVar 0 then throwError "mojo_part: the goal reads the membership"
  listOf r α (Expr.lam `p α (body.lowerLooseBVars 1 1) .default) paths

/-- **`listGoal`, split on the comparisons decided neither way**: when it fails and an exit's
comparison `q` was decided neither way and not split on yet (`splits`), the goal by
`Decidable.byCases` on `q`, each case `depth - 1` deep from the state before the failure, with
the hypothesis `q` or `¬ q` (its numerals evaluated, `litify`, for `omega`). -/
partial def splitGoal (r : IO.Ref Memo) (ty : Expr) (splits : List Expr) (depth : Nat) :
    M Expr := do
  let st1 ← get
  let m1 ← r.get
  let s ← (saveState : MetaM Meta.SavedState)
  try
    listGoal r ty
  catch ex =>
    let qs := (← get).undec.toList.filter (!splits.contains ·)
    let some q := qs.head? | throw ex
    if depth == 0 then throw ex
    dbg m!"mojo_part: split on {q} after: {ex.toMessageData}"
    let dbgs := (← get).dbgs
    (s.restore : MetaM Unit)
    set { st1 with dbgs }
    let case (q' : Expr) : M Expr := do
      withLocalDeclD (← mkFreshUserName `h) (← litify q') fun h => do
        let cur ← get
        set { st1 with undec := #[], opens := cur.opens, dbgs := cur.dbgs }
        r.set m1
        mkLambdaFVars #[h] (← splitGoal r ty (q :: splits) (depth - 1))
    let h1 ← case q
    let h2 ← case (mkNot q)
    let cur ← get
    set { st1 with opens := cur.opens, dbgs := cur.dbgs }
    r.set m1
    mkAppOptM ``Decidable.byCases #[q, ty, none, h1, h2]

/-- **`mojo_part` on goal `g`**: `splitGoal` two splits deep, with the parts of the local
context's hypotheses and the launch facts (`withFacts`); the goals it leaves open. -/
def run (g : MVarId) : TacticM (Array MVarId) := g.withContext do
  -- the kernel takes no metavariables, so the local context's are instantiated first
  let lctx ← instantiateLCtxMVars (← getLCtx)
  withLCtx lctx (← getLocalInstances) do
    let ty := (← instantiateMVars (← g.getType)).consumeMData
    let r ← IO.mkRef ({} : Memo)
    let (p, st) ← (withFacts (splitGoal r ty [] 2)).run { name := "mojo_part" }
    g.assign (hint p ty)
    for m in st.dbgs do logInfo m
    return st.opens

end Part

/-- **`mojo_part`**: proves `∀ p ∈ paths, Ret V (Elem …) p ∨ Kernel.Parts c V p`, the premise of
`Kernel.rets_of_parts` at one thread, or one path's `Ret V (Elem …) p ∨ Kernel.Parts c V p`
(`Part.splitGoal`): each path parts from `V` at an exit to another label (`Kernel.Parts`, in
strict mode) or is a `Ret` by mojo_ret's proof of one path, the goals that one leaves open logged
(`mojo_part: open goal`) and left; split on a comparison that an exit's `omega` decided neither
way. -/
syntax (name := mojoPart) "mojo_part" : tactic

open Lean Elab Tactic in
/-- `mojo_part`'s elaborator: `Part.run` on the main goal, which the goals it leaves open
replace. -/
@[tactic mojoPart] def evalMojoPart : Tactic := fun _ => do
  let g ← getMainGoal
  let gs ← Part.run g
  replaceMainGoal gs.toList

end MojoProof.Sym
