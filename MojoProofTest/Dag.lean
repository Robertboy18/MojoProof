import MojoProof.Sym.Dag
import MojoProof.Sym.DagRun
import MojoProof.Sym.WaitAt
import MojoProof.Kernels.FootLoopEval
import MojoProofTest.Triton

/-!
# Tests of the block graph's checks (MojoProof/Sym/Dag.lean)

At Triton's vector adds of tests/triton, after the expansion of their predicated loads and stores
(`vadd128`, `vadd1024` and `vadd1024v4` of MojoProofTest/Triton.lean: blocks of 128, of 1024, and of
1024 with 16-byte accesses): the counts docs/proofs/dag.md gives (blocks, edges, the paths from the
entry block to a `ret` and the blocks on them, with and without a `br i1` on a register the path
already branched on going the way it went), and the order check `Func.forward` and the
single-definition check `Func.ssa`, which they pass; at vadd_b1024.ll, the two checks as theorems
and their consequences for its labels and registers, for the blocks a run of one frame takes and for
the registers it keeps, and the guard of each block of its 24 predicated loads and stores at the
block's entry, with what `Block.sound_ptrs` asks there (MojoProof/Sym/DagRun.lean), the guards `%20`
to `%27` as the launch's comparisons of the thread's offsets against `%3`, which the start sets to
the launch's argument `n`, so at every launch of at most `2^21` blocks each guarded block is entered
with its offset below `n` (one kernel's guard proof: vadd_b1024.ll's positions, registers and eight
cases, by hand), there `%(29 + 2 j)` the pointer into `x` and `%20` to `%27` 1-bit words to a run's
end (`Cond.bool` of the 23 later blocks that branch on them, and of the entry's `br i1 %20` at
every valid launch), and what the offsets' words are past that bound; the check of each block and
of each edge that makes every run's blocks a path the path checker accepts, which vadd_b128.ll and
vadd_b1024.ll pass and vadd_b1024_d16.ll fails. The order check fails on a function with a loop and
on one without whose blocks are listed out of order, which passes `Func.forwardBy` at another rank;
the single-definition check fails on a function with a result defined twice and on one with a
result that is a parameter. `vadd1024_guard`, `vadd1024_guard_icmp`, `vadd1024_guard_at`,
`vadd1024_guard_lt` and `vadd1024_guard_grid` are `guard_entry`, `guard_icmp_fn`, `guard_at_stmt`,
`guard_lt_stmt` and `guard_grid_stmt` with less (each docstring says what).
-/

namespace MojoProofTest.Dag

open MojoProof.LLVM MojoProofTest.Triton

/-! The counts. -/

/-- For each block of function `fn`, by label, from the last block to the first: the number of
paths from it to a `ret` and of the blocks on them, counted with repeats (a `ret` block's one path
of one block; another block's paths are its destinations' with it in front, a destination not
counted yet or no block's label counting none). At a function `Func.forward` accepts, each
destination is counted before its source. -/
def walks (fn : Func) : List (Nat × Nat × Nat) :=
  fn.blocks.toList.foldr (fun b acc =>
    let (n, k) := match b.term with
      | .ret _ => (1, 0)
      | t => t.dests.foldl (fun (n, k) d =>
          ((acc.lookup d).map fun (n', k') => (n + n', k + k')).getD (n, k)) (0, 0)
    (b.label, n, k + n) :: acc) []

/-- The number of paths from function `fn`'s entry block to a `ret` and of the blocks on them
(`walks`). -/
def walksFrom (fn : Func) : Option (Nat × Nat) :=
  (fn.blocks[0]?).bind fun b => (walks fn).lookup b.label

/-- The number of paths from block `l` of function `fn` to a `ret` and of the blocks on them,
counted with repeats, when a `br i1` on a register the path already branched on goes the way it
went then (`asg`: the registers with the side taken), at most `fuel` blocks deep. -/
def decided (fn : Func) : Nat → List (Value × Bool) → Nat → Nat × Nat
  | 0, _, _ => (0, 0)
  | fuel + 1, asg, l => match fn.blocks.find? (·.label == l) with
    | none => (0, 0)
    | some b =>
      let sub : List (Nat × Nat) := match b.term with
        | .ret _ => [(1, 0)]
        | .condBr c t f => match asg.lookup c with
          | some true => [decided fn fuel asg t]
          | some false => [decided fn fuel asg f]
          | none => [decided fn fuel ((c, true) :: asg) t, decided fn fuel ((c, false) :: asg) f]
        | t => t.dests.map fun d => decided fn fuel asg d
      let n := (sub.map (·.1)).sum
      (n, (sub.map (·.2)).sum + n)

/-- `decided` from function `fn`'s entry block, with no register decided and fuel for every
block. -/
def decidedFrom (fn : Func) : Option (Nat × Nat) :=
  (fn.blocks[0]?).map fun b => decided fn (fn.blocks.size + 1) [] b.label

/-- The number of edges of function `fn`, with repeats, and of distinct ones. -/
def edges (fn : Func) : Nat × Nat :=
  let es := fn.blocks.toList.flatMap fun b => b.term.dests.map (b.label, ·)
  (es.length, es.eraseDups.length)

-- vadd_b1024.ll: 49 blocks and 72 edges; 2^24 paths of 620,756,992 blocks in all; 256 paths of
-- 9,472 blocks when a branch on a register already tested goes the way it went.
#guard vadd1024.fn_0.blocks.size == 49
#guard edges vadd1024.fn_0 == (72, 72)
#guard walksFrom vadd1024.fn_0 == some (16777216, 620756992)
#guard decidedFrom vadd1024.fn_0 == some (256, 9472)
-- vadd_b1024_d16.ll: 13 blocks, 18 edges, 64 paths of 640 blocks, 4 of 40 decided.
#guard vadd1024v4.fn_0.blocks.size == 13
#guard edges vadd1024v4.fn_0 == (18, 18)
#guard walksFrom vadd1024v4.fn_0 == some (64, 640)
#guard decidedFrom vadd1024v4.fn_0 == some (4, 40)
-- vadd_b128.ll, whose paths `mojo_foot` reads: 7 blocks, 9 edges, 8 paths of 44 blocks, 2 of 11
-- decided.
#guard vadd128.fn_0.blocks.size == 7
#guard edges vadd128.fn_0 == (9, 9)
#guard walksFrom vadd128.fn_0 == some (8, 44)
#guard decidedFrom vadd128.fn_0 == some (2, 11)

/-! The two checks on the three files, and at vadd_b1024.ll as theorems. -/

#guard [vadd128.fn_0, vadd1024.fn_0, vadd1024v4.fn_0].all fun fn => fn.forward && fn.ssa

/-- vadd_b1024.ll's kernel lists its blocks in an order of its graph (`Func.forward`). -/
theorem vadd1024_forward : vadd1024.fn_0.forward = true := by decide +kernel

/-- vadd_b1024.ll's kernel defines each register once (`Func.ssa`). -/
theorem vadd1024_ssa : vadd1024.fn_0.ssa = true := by decide +kernel

/-- **vadd_b1024.ll's labels along edges are distinct**: every list of labels of its kernel each
of which has an edge to the next (`Func.nodup_of_isChain` at `Func.pos`). -/
theorem vadd1024_nodup {l : List Nat} (hl : l.IsChain vadd1024.fn_0.Edge) : l.Nodup :=
  Func.nodup_of_isChain vadd1024_forward hl

/-- **vadd_b1024.ll meets each register's definition once along edges**: along every list of
labels of its kernel each of which has an edge to the next, at most one label's block defines
register `r`, for every `r` (`Func.definesAt_le_one`). -/
theorem vadd1024_once {l : List Nat} (hl : l.IsChain vadd1024.fn_0.Edge) (r : Nat) :
    (l.filter (vadd1024.fn_0.definesAt · r)).length ≤ 1 :=
  Func.definesAt_le_one vadd1024_forward vadd1024_ssa hl r

/-- **vadd_b1024.ll's kernel takes each block once along a run of one frame**: for every run
`FrameSteps c t m w t' m'` of one frame along the blocks `w` (no call, no return) from a thread
whose top frame runs its kernel, `w` has no label twice and at most one label of `w` has a block
that defines register `r`, for every `r` (`MojoProof.Sym.FrameSteps.nodup`,
`MojoProof.Sym.FrameSteps.isChain`, `vadd1024_once`). -/
theorem vadd1024_steps {c : MojoProof.Sem.Ctx} {t t' : MojoProof.Sem.Thread}
    {m m' : MojoProof.Sem.Mem} {w : List Nat} {f : MojoProof.Sem.Frame}
    {rest : List MojoProof.Sem.Frame} (h : MojoProof.Sym.FrameSteps c t m w t' m')
    (hf : t.frames = f :: rest) (hfn : f.fn = vadd1024.fn_0) :
    w.Nodup ∧ ∀ r, (w.filter (vadd1024.fn_0.definesAt · r)).length ≤ 1 :=
  ⟨h.nodup (rk := vadd1024.fn_0.pos) hf (by rw [hfn]; exact vadd1024_forward),
    vadd1024_once (by rw [← hfn]; exact h.isChain hf)⟩

/-- **vadd_b1024.ll's registers keep their one definition's value along a run of one frame**: for
every run `FrameSteps c t m w t' m'` of one frame from frames `f :: rest` to `f' :: rest'` whose
top frame runs its kernel, a register `r` that statement `i` of `f`'s block, before `f.pc`, has as
its result (the 8 conditions `%20` to `%27` of its 24 predicated calls are statements 13 to 20 of
its entry block) holds `f`'s value at `f'` (`MojoProof.Sym.FrameSteps.regs_def`). -/
theorem vadd1024_regs {c : MojoProof.Sem.Ctx} {t t' : MojoProof.Sem.Thread}
    {m m' : MojoProof.Sem.Mem} {w : List Nat} {f f' : MojoProof.Sem.Frame}
    {rest rest' : List MojoProof.Sem.Frame} {b : Block} {i r : Nat}
    (h : MojoProof.Sym.FrameSteps c t m w t' m') (hf : t.frames = f :: rest)
    (ht' : t'.frames = f' :: rest') (hfn : f.fn = vadd1024.fn_0)
    (hb : f.fn.blocks.find? (·.label == f.label) = some b) (hi : i < b.stmts.size)
    (hpc : i < f.pc) (hres : b.stmts[i].res = some r) : f'.regs r = f.regs r :=
  h.regs_def (rk := vadd1024.fn_0.pos) hf ht' (by rw [hfn]; exact vadd1024_forward)
    (by rw [hfn]; exact vadd1024_ssa) hb hi hpc hres

-- statements 13 to 20 of vadd_b1024.ll's entry block define `%20` to `%27`, each the condition of
-- three of its kernel's conditional branches
#guard (vadd1024.fn_0.blocks[0]?.map fun b => (b.stmts.toList.drop 13).take 8 |>.map fun st =>
  st.res.map (vadd1024.fn_0.names.getD · "")) ==
    some ((List.range 8).map fun i => some (toString (20 + i)))
#guard (List.range 8).all fun i => (vadd1024.fn_0.blocks[0]?.bind (·.stmts[13 + i]?)).any fun st =>
  (vadd1024.fn_0.blocks.toList.filter fun b => match b.term, st.res with
    | .condBr (.loc x) _ _, some y => x == y
    | _, _ => false).length == 3

/-- Whether the block checker accepts each block of function `fn` of program `P` from its
`phiCount` with `SState.exitAt` (`summarizeAt`), and the exit of its summary enters each of its
destinations after their `phi`s (`Exit.pc` is `phiCount`): the premises of
`MojoProof.Sym.coversPathAt_blocks` at the summaries `summarizeAt` gives. -/
def blocksOk (P : Program) (fn : Func) : Bool :=
  fn.blocks.toList.all fun b =>
    match MojoProof.Sym.summarizeAt false P fn b.label (MojoProof.Sym.phiCount fn b.label)
        (fun σ tm => σ.exitAt fn b.label tm) with
    | some S => b.term.dests.all fun d => S.exit.pc fn d == MojoProof.Sym.phiCount fn d
    | none => false

-- One summary of each block and one check of each edge: they pass at vadd_b128.ll and at
-- vadd_b1024.ll (49 summaries and 72 edges for its 2^24 paths), and fail at vadd_b1024_d16.ll,
-- whose joins take `zeroinitializer` of `{ i32, i32, i32, i32 }` on the bypass edge.
#guard blocksOk vadd128.prog vadd128.fn_0
#guard blocksOk vadd1024.prog vadd1024.fn_0
#guard !blocksOk vadd1024v4.prog vadd1024v4.fn_0

/-! The guard of an access block. -/

/-- **vadd_b1024.ll's blocks after a conditional branch are entered with its condition's bit
set, after a run to their entry**: for every run `FrameSteps c t m w t' m'` of one frame from
frames `f :: rest` whose top frame runs its kernel, register `x` that statement `i` of `f`'s
block, before `f.pc`, has as its result (the conditions `%20` to `%27` are statements 13 to 20 of
its entry block), and block `v` that the run takes after its first, whose one predecessor `u` ends
in `br i1 %x, label %v, label %e` with `e` another label (the 24 blocks of its predicated loads and
stores, below): the run is a run of one frame to a thread at `v`'s entry, after its `phi`s, then
one from there, and that thread holds `f`'s value at `x`, a word whose bit 0 is 1
(`MojoProof.Sym.FrameSteps.guard_def`, at the order and single-definition checks above). -/
theorem guard_entry {c : MojoProof.Sem.Ctx} {t t' : MojoProof.Sem.Thread}
    {m m' : MojoProof.Sem.Mem} {w : List Nat} {f : MojoProof.Sem.Frame}
    {rest : List MojoProof.Sem.Frame} {b b' : Block} {i u v x e : Nat}
    (h : MojoProof.Sym.FrameSteps c t m w t' m') (hf : t.frames = f :: rest)
    (hfn : f.fn = vadd1024.fn_0)
    (hb : f.fn.blocks.find? (·.label == f.label) = some b) (hi : i < b.stmts.size)
    (hpc : i < f.pc) (hres : b.stmts[i].res = some x)
    (hu : vadd1024.fn_0.blocks.find? (·.label == u) = some b')
    (hT : b'.term = .condBr (.loc x) v e) (hne : v ≠ e)
    (hp : ∀ a, vadd1024.fn_0.Edge a v → a = u) (hv : v ∈ w.tail) :
    ∃ w₀ w' t₁ m₁ f₁, w = w₀ ++ u :: v :: w' ∧
      MojoProof.Sym.FrameSteps c t m (w₀ ++ [u, v]) t₁ m₁ ∧ t₁.frames = f₁ :: rest ∧
      f₁.fn = vadd1024.fn_0 ∧ f₁.label = v ∧ f₁.pc = MojoProof.Sym.phiCount vadd1024.fn_0 v ∧
      MojoProof.Sym.FrameSteps c t₁ m₁ (v :: w') t' m' ∧ f₁.regs x = f.regs x ∧
      ∃ (n : Nat) (bv : BitVec n), f.regs x = some (.bits n bv) ∧ bv.getLsbD 0 = true := by
  obtain ⟨w₀, w', t₁, m₁, f₁, hw, hP, h₁, hfn₁, hl₁, hp₁, hR, hk, hx⟩ :=
    h.guard_def hf (by rw [hfn]; exact vadd1024_forward) (by rw [hfn]; exact vadd1024_ssa) hb hi
      hpc hres (by rw [hfn]; exact hu) hT hne (by rw [hfn]; exact hp) hv
  exact ⟨w₀, w', t₁, m₁, f₁, hw, hP, h₁, hfn₁.trans hfn, hl₁, by rw [hp₁, hfn], hR, hk, hx⟩

/-- `guard_entry` without the run to the block's entry. -/
theorem vadd1024_guard {c : MojoProof.Sem.Ctx} {t t' : MojoProof.Sem.Thread}
    {m m' : MojoProof.Sem.Mem} {w : List Nat} {f : MojoProof.Sem.Frame}
    {rest : List MojoProof.Sem.Frame} {b b' : Block} {i u v x e : Nat}
    (h : MojoProof.Sym.FrameSteps c t m w t' m') (hf : t.frames = f :: rest)
    (hfn : f.fn = vadd1024.fn_0)
    (hb : f.fn.blocks.find? (·.label == f.label) = some b) (hi : i < b.stmts.size)
    (hpc : i < f.pc) (hres : b.stmts[i].res = some x)
    (hu : vadd1024.fn_0.blocks.find? (·.label == u) = some b')
    (hT : b'.term = .condBr (.loc x) v e) (hne : v ≠ e)
    (hp : ∀ a, vadd1024.fn_0.Edge a v → a = u) (hv : v ∈ w.tail) :
    ∃ w₀ w' t₁ m₁ f₁, w = w₀ ++ u :: v :: w' ∧ t₁.frames = f₁ :: rest ∧
      f₁.fn = vadd1024.fn_0 ∧ f₁.label = v ∧ f₁.pc = MojoProof.Sym.phiCount vadd1024.fn_0 v ∧
      MojoProof.Sym.FrameSteps c t₁ m₁ (v :: w') t' m' ∧ f₁.regs x = f.regs x ∧
      ∃ (n : Nat) (bv : BitVec n), f.regs x = some (.bits n bv) ∧ bv.getLsbD 0 = true := by
  obtain ⟨w₀, w', t₁, m₁, f₁, hw, -, h₁, hfn₁, hl₁, hp₁, hR, hk, hx⟩ :=
    guard_entry h hf hfn hb hi hpc hres hu hT hne hp hv
  exact ⟨w₀, w', t₁, m₁, f₁, hw, h₁, hfn₁, hl₁, hp₁, hR, hk, hx⟩

/-- **vadd_b1024.ll's blocks after a conditional branch are entered with their condition's
comparison, from a frame before it**: for every run `FrameSteps c t m w t' m'` of one frame from
frames `f :: rest` whose top frame runs its kernel, statement `i` of `f`'s block at or after
`f.pc`, `icmp p ty a₁ a₂` with result `x` (at the kernel's entry, `f.pc = 0` at its first block,
each of the conditions `%20` to `%27`, statements 13 to 20, below), and block `v` that the run
takes after its first, whose one predecessor `u` ends in `br i1 %x, label %v, label %e` with `e`
another label: the steps from `t` reach the statement at a frame `f₂` of the kernel at `f`'s block
and position `i`, holding
`f`'s value at each register that no statement of the block from `f.pc` to before `i` has as its
result, where `a₁` and `a₂` evaluate at the step's scope (`f₂`'s registers) to values whose
`icmpV` is a word `r` with bit 0 set that the statement's step sets at `x`, and then, by a run of
one frame, a thread at `v`'s entry after its `phi`s holding `r` at `x`, from which the run goes on
(`MojoProof.Sym.FrameSteps.guard_exec`, `MojoProof.Sem.exec_icmp_res`). -/
theorem guard_icmp_fn {c : MojoProof.Sem.Ctx} {t t' : MojoProof.Sem.Thread}
    {m m' : MojoProof.Sem.Mem} {w : List Nat} {f : MojoProof.Sem.Frame}
    {rest : List MojoProof.Sem.Frame} {b b' : Block} {i u v x e : Nat} {p : ICmp} {ty : Ty}
    {a₁ a₂ : Value} (h : MojoProof.Sym.FrameSteps c t m w t' m') (hf : t.frames = f :: rest)
    (hfn : f.fn = vadd1024.fn_0)
    (hb : f.fn.blocks.find? (·.label == f.label) = some b) (hi : i < b.stmts.size)
    (hpc : f.pc ≤ i) (hres : b.stmts[i].res = some x) (hI : b.stmts[i].inst = .icmp p ty a₁ a₂)
    (hu : vadd1024.fn_0.blocks.find? (·.label == u) = some b')
    (hT : b'.term = .condBr (.loc x) v e) (hne : v ≠ e)
    (hp : ∀ a, vadd1024.fn_0.Edge a v → a = u) (hv : v ∈ w.tail) :
    ∃ t₂ m₂ f₂ t₃ m₃ f₃, MojoProof.Sym.Steps c t m t₂ m₂ ∧ t₂.frames = f₂ :: rest ∧
      f₂.fn = vadd1024.fn_0 ∧ f₂.label = f.label ∧ f₂.pc = i ∧
      MojoProof.Sem.step c t₂ m₂ = .ok (.next t₃ m₃) ∧ t₃.frames = f₃ :: rest ∧
      (∀ r, (∀ j (hj : j < b.stmts.size), f.pc ≤ j → j < i → b.stmts[j].res ≠ some r) →
        f₂.regs r = f.regs r) ∧ ∃ va vb r,
        MojoProof.Sem.evalV (c.scope m₂ f₂ t₂.k) ty a₁ = .ok va ∧
        MojoProof.Sem.evalV (c.scope m₂ f₂ t₂.k) ty a₂ = .ok vb ∧
        MojoProof.Sem.icmpV c.prog.layout m₂ p ty va vb = .ok r ∧ f₃.regs x = some r ∧
        (∃ (n : Nat) (bv : BitVec n), r = .bits n bv ∧ bv.getLsbD 0 = true) ∧
        ∃ w₀ w' t₁ m₁ f₁, w = w₀ ++ u :: v :: w' ∧
          MojoProof.Sym.FrameSteps c t₃ m₃ (w₀ ++ [u, v]) t₁ m₁ ∧ t₁.frames = f₁ :: rest ∧
          f₁.fn = vadd1024.fn_0 ∧ f₁.label = v ∧
          f₁.pc = MojoProof.Sym.phiCount vadd1024.fn_0 v ∧
          MojoProof.Sym.FrameSteps c t₁ m₁ (v :: w') t' m' ∧ f₁.regs x = some r := by
  obtain ⟨t₂, m₂, f₂, t₃, m₃, f₃, hS, h₂, hfn₂, hl₂, hp₂, hs₂, h₃, ⟨m'', he⟩, hK, w₀, w', t₁, m₁,
    f₁, hw, hP, h₁, hfn₁, hl₁, hp₁, hR, hk, n, bv, hx, hbit⟩ :=
    h.guard_exec (rk := vadd1024.fn_0.pos) hf (by rw [hfn]; exact vadd1024_forward)
      (by rw [hfn]; exact vadd1024_ssa) hb hi hpc hres (by rw [hfn]; exact hu) hT hne
      (by rw [hfn]; exact hp) hv
  obtain ⟨va, vb, r, ha, hb₂, hr, hx'⟩ := MojoProof.Sem.exec_icmp_res he hI hres
  rw [hx'] at hx
  obtain rfl := Option.some.inj hx
  exact ⟨t₂, m₂, f₂, t₃, m₃, f₃, hS, h₂, hfn₂.trans hfn, hl₂, hp₂, hs₂, h₃, hK, va, vb, _, ha, hb₂,
    hr, hx', ⟨n, bv, rfl, hbit⟩, w₀, w', t₁, m₁, f₁, hw, hP, h₁, hfn₁.trans hfn, hl₁,
    by rw [hp₁, hfn], hR, hk.trans hx'⟩

/-- `guard_icmp_fn` without `f₂`'s function. -/
theorem vadd1024_guard_icmp {c : MojoProof.Sem.Ctx} {t t' : MojoProof.Sem.Thread}
    {m m' : MojoProof.Sem.Mem} {w : List Nat} {f : MojoProof.Sem.Frame}
    {rest : List MojoProof.Sem.Frame} {b b' : Block} {i u v x e : Nat} {p : ICmp} {ty : Ty}
    {a₁ a₂ : Value} (h : MojoProof.Sym.FrameSteps c t m w t' m') (hf : t.frames = f :: rest)
    (hfn : f.fn = vadd1024.fn_0)
    (hb : f.fn.blocks.find? (·.label == f.label) = some b) (hi : i < b.stmts.size)
    (hpc : f.pc ≤ i) (hres : b.stmts[i].res = some x) (hI : b.stmts[i].inst = .icmp p ty a₁ a₂)
    (hu : vadd1024.fn_0.blocks.find? (·.label == u) = some b')
    (hT : b'.term = .condBr (.loc x) v e) (hne : v ≠ e)
    (hp : ∀ a, vadd1024.fn_0.Edge a v → a = u) (hv : v ∈ w.tail) :
    ∃ t₂ m₂ f₂ t₃ m₃ f₃, MojoProof.Sym.Steps c t m t₂ m₂ ∧ t₂.frames = f₂ :: rest ∧
      f₂.label = f.label ∧ f₂.pc = i ∧ MojoProof.Sem.step c t₂ m₂ = .ok (.next t₃ m₃) ∧
      t₃.frames = f₃ :: rest ∧
      (∀ r, (∀ j (hj : j < b.stmts.size), f.pc ≤ j → j < i → b.stmts[j].res ≠ some r) →
        f₂.regs r = f.regs r) ∧ ∃ va vb r,
        MojoProof.Sem.evalV (c.scope m₂ f₂ t₂.k) ty a₁ = .ok va ∧
        MojoProof.Sem.evalV (c.scope m₂ f₂ t₂.k) ty a₂ = .ok vb ∧
        MojoProof.Sem.icmpV c.prog.layout m₂ p ty va vb = .ok r ∧ f₃.regs x = some r ∧
        (∃ (n : Nat) (bv : BitVec n), r = .bits n bv ∧ bv.getLsbD 0 = true) ∧
        ∃ w₀ w' t₁ m₁ f₁, w = w₀ ++ u :: v :: w' ∧
          MojoProof.Sym.FrameSteps c t₃ m₃ (w₀ ++ [u, v]) t₁ m₁ ∧ t₁.frames = f₁ :: rest ∧
          f₁.fn = vadd1024.fn_0 ∧ f₁.label = v ∧
          f₁.pc = MojoProof.Sym.phiCount vadd1024.fn_0 v ∧
          MojoProof.Sym.FrameSteps c t₁ m₁ (v :: w') t' m' ∧ f₁.regs x = some r := by
  obtain ⟨t₂, m₂, f₂, t₃, m₃, f₃, hS, h₂, -, r⟩ :=
    guard_icmp_fn h hf hfn hb hi hpc hres hI hu hT hne hp hv
  exact ⟨t₂, m₂, f₂, t₃, m₃, f₃, hS, h₂, r⟩

/-! The first guard at the launch's values. -/

open MojoProof.Sem MojoProof.Sym in
/-- Two `exec`s of one statement that continue continue with one frame. -/
private theorem exec_det {c : Ctx} {s : Scope} {k : Nat} {f f₁ f₂ : Frame} {st : Stmt}
    {m₁ m₂ : Mem} (h₁ : exec c s k f st = .ok (.next f₁ m₁))
    (h₂ : exec c s k f st = .ok (.next f₂ m₂)) : f₁ = f₂ :=
  (Eff.next.inj (Except.ok.inj (h₁.symm.trans h₂))).1

open MojoProof.Sem MojoProof.Sym in
/-- A `bin` statement with result `xr` whose operands evaluate to `x` and `y`, combined to `r`,
continues with a frame holding `r` at `xr` (`exec_bin`). -/
private theorem bin_set {c : Ctx} {s : Scope} {k : Nat} {g g' : Frame} {m'' : Mem} {st : Stmt}
    {op fl t a b x y r} {xr : Nat} (he : exec c s k g st = .ok (.next g' m''))
    (hmd : st.checkMd = .ok ()) (hi : st.inst = .bin op fl t a b) (hx : st.res = some xr)
    (ha : evalV s t a = .ok x) (hb : evalV s t b = .ok y)
    (hr : lanes2 (fun _ => intBin (c.prog.layout.scalarBits t.elt) op fl) x y = .ok r) :
    g'.regs xr = some r := by
  obtain rfl := exec_det he (exec_bin hmd hi ha hb hr)
  simp [Frame.set, hx]

open MojoProof.Sem MojoProof.Sym in
/-- A call with result `xr` of a declaration of vadd_b1024.ll's program that reads the special
register `r` along `d`, whose return attributes keep the 32-bit word of each value from `r.lo`
to below `r.hi d`, at an environment whose value there is in that range, continues with a frame
holding that value's word at `xr` (`exec_sreg`, `withAttrs_ofNat`). -/
private theorem call_set {c : Ctx} {s : Scope} {k : Nat} {g g' : Frame} {m'' : Mem}
    {st : Stmt} {fm ty gname fn} {r : SReg} {d : Dim} {xr : Nat} (hP : c.prog = vadd1024.prog)
    (he : exec c s k g st = .ok (.next g' m''))
    (hmd : st.checkMd = .ok ()) (hi : st.inst = .call fm ty (.fn gname) [])
    (hx : st.res = some xr)
    (hfn : vadd1024.prog.module.funcs.find? (·.name == gname) = some fn)
    (hg : vadd1024.prog.intrinsics.lookup gname = some (.sreg r d)) (hfm : (fm == {}) = true)
    (hd : fn.blocks.isEmpty = true) (hp : fn.callPreBad fm ty [] = none)
    (hc : fn.check vadd1024.prog.module (some (.sreg r d)) = .ok ())
    (hr : fn.ret = .int 32) (hA : ∀ a ∈ fn.retAttrs, keepsWord 32 r.lo (r.hi d) a = true)
    (hk : r.hi d ≤ 2 ^ 32) (hb : r.lo ≤ c.env.sreg r d ∧ c.env.sreg r d < r.hi d) :
    g'.regs xr = some (.bits 32 (BitVec.ofNat 32 (c.env.sreg r d))) := by
  have hw := withAttrs_ofNat (l := c.prog.layout) (m := s.mem) (attrs := fn.retAttrs)
    (by omega) hb hA
  rw [← hr] at hw
  obtain rfl := exec_det he (exec_sreg hmd hi (by rw [hP]; exact hfn) (by rw [hP]; exact hg) hfm
    hd hp (by rw [hP]; exact hc) hw)
  simp [Frame.set, hx]

/-- The `and` of the 32-bit word of `t < 2^32` with 127, for every flags `fl`, is the word of
`t % 128`. -/
private theorem and_mod (fl : IntFlags) {t : Nat} (ht : t < 2 ^ 32) :
    MojoProof.Sem.intBin 32 .and fl (.bits 32 (BitVec.ofNat 32 t))
      (.bits 32 (BitVec.ofInt 32 127)) = .ok (.bits 32 (BitVec.ofNat 32 (t % 128))) := by
  have e : BitVec.ofNat 32 t &&& BitVec.ofInt 32 127 = BitVec.ofNat 32 (t % 128) := by
    apply BitVec.eq_of_toNat_eq
    rw [BitVec.toNat_and, BitVec.toNat_ofNat, BitVec.toNat_ofNat, Nat.mod_eq_of_lt ht,
      show (BitVec.ofInt 32 127).toNat = 2 ^ 7 - 1 from rfl, Nat.and_two_pow_sub_one_eq_mod]
    omega
  simp only [MojoProof.Sem.intBin, and_self, dite_true, BitVec.cast_eq, MojoProof.Sem.intBits, e,
    Bool.false_eq_true, ↓reduceIte]
  rfl

/-- vadd_b1024.ll's entry block, label 6. -/
private abbrev entryB : Block := vadd1024.fn_0.blocks[0]!

open MojoProof.Sem MojoProof.Sym in
/-- **Statements 0 to 4 of vadd_b1024.ll's entry block**, for every valid launch `L`, thread
number `k`, context `c` at `L.env k` running vadd_b1024.ll's program with block index `ctaid.x`
below `2^21`, and run `FrameSteps c t m w t' m'` of one frame that leaves its first block, from
frames `f :: rest` whose top frame is at the kernel's entry (block 6, position 0): the steps from
`t` reach a frame `g₉` of the block at statement 5, from which the run goes on, holding at `%8`
the 32-bit word of `ctaid.x * 2^10`, at `%9` that of `tid.x`, at `%11` that of
`ctaid.x * 2^10 + tid.x % 128` (the two `call`s, `shl`, `and`, `or disjoint`) and at `%3` and
`%0` `f`'s values. -/
private theorem entry_walk {c : Ctx} {L : Launch} {k : Nat} {t t' : Thread} {m m' : Mem}
    {w : List Nat} {f : Frame} {rest : List Frame}
    (hL : L.Valid) (hc : c.env = L.env k) (hP : c.prog = vadd1024.prog)
    (hcta : (L.env k).sreg .ctaid .x < 2 ^ 21)
    (h : FrameSteps c t m w t' m') (hf : t.frames = f :: rest) (hfn : f.fn = vadd1024.fn_0)
    (hl : f.label = 6) (hp0 : f.pc = 0) (hw : w.tail ≠ []) :
    ∃ t₉ m₉ g₉, Steps c t m t₉ m₉ ∧ t₉.frames = g₉ :: rest ∧ g₉.fn = vadd1024.fn_0 ∧
      g₉.label = 6 ∧ g₉.pc = 5 ∧ FrameSteps c t₉ m₉ w t' m' ∧
      g₉.regs 8 = some (.bits 32 (BitVec.ofNat 32 ((L.env k).sreg .ctaid .x * 2 ^ 10))) ∧
      g₉.regs 9 = some (.bits 32 (BitVec.ofNat 32 ((L.env k).sreg .tid .x))) ∧
      g₉.regs 11 = some (.bits 32 (BitVec.ofNat 32
        ((L.env k).sreg .ctaid .x * 2 ^ 10 + (L.env k).sreg .tid .x % 128))) ∧
      g₉.regs 3 = f.regs 3 ∧ g₉.regs 0 = f.regs 0 := by
  have hb : f.fn.blocks.find? (·.label == f.label) = some entryB := by rw [hfn, hl]; rfl
  have htid := (Launch.sreg_lt hL k .x).1
  -- statement 0, `%7 = call @llvm.nvvm.read.ptx.sreg.ctaid.x()`
  obtain ⟨t₀, m₀, g₀, t₁, m₁, g₁, hS₀, -, -, -, -, hs₀, h₁, hfn₁, hl₁, hp₁, ⟨_, he₀⟩, hR₁,
    hK₀⟩ := h.exec_at hf hb hw (i := 0) (by omega) (by decide +kernel)
  have r7 := call_set hP he₀ rfl rfl rfl rfl rfl rfl rfl rfl rfl rfl (by decide +kernel)
    (by decide) (by rw [hc]; exact Launch.sreg_bound hL k _ _)
  rw [hc] at r7
  have k3₁ : g₁.regs 3 = f.regs 3 :=
    (exec_regs he₀ (r := 3) (by decide +kernel)).trans (hK₀ 3 fun j _ _ _ => by omega)
  have k0₁ : g₁.regs 0 = f.regs 0 :=
    (exec_regs he₀ (r := 0) (by decide +kernel)).trans (hK₀ 0 fun j _ _ _ => by omega)
  -- statement 1, `%8 = shl i32 %7, 10`
  have hb₁ : g₁.fn.blocks.find? (·.label == g₁.label) = some entryB := by
    rw [hfn₁, hl₁]; exact hb
  obtain ⟨t₂, m₂, g₂, t₃, m₃, g₃, hS₁, -, -, -, -, hs₁, h₃, hfn₃, hl₃, hp₃, ⟨_, he₁⟩, hR₃,
    hK₁⟩ := hR₁.exec_at h₁ hb₁ hw (i := 1) (by omega) (by decide +kernel)
  have hshl := intBin_shl_ofNat (w := 32) (a := (L.env k).sreg .ctaid .x) (k := 10) {}
    (by decide) (by omega)
  have r8 := bin_set he₁ rfl rfl rfl (evalV_loc ((hK₁ 7 fun j _ _ _ => by omega).trans r7))
    (evalV_int_ofNat _ 32 10) (by rw [hP]; exact hshl)
  have k3₃ : g₃.regs 3 = f.regs 3 :=
    (exec_regs he₁ (r := 3) (by decide +kernel)).trans
      ((hK₁ 3 fun j _ _ _ => by omega).trans k3₁)
  have k0₃ : g₃.regs 0 = f.regs 0 :=
    (exec_regs he₁ (r := 0) (by decide +kernel)).trans
      ((hK₁ 0 fun j _ _ _ => by omega).trans k0₁)
  -- statement 2, `%9 = call @llvm.nvvm.read.ptx.sreg.tid.x()`
  have hb₃ : g₃.fn.blocks.find? (·.label == g₃.label) = some entryB := by
    rw [hfn₃, hl₃]; exact hb₁
  obtain ⟨t₄, m₄, g₄, t₅, m₅, g₅, hS₂, -, -, -, -, hs₂, h₅, hfn₅, hl₅, hp₅, ⟨_, he₂⟩, hR₅,
    hK₂⟩ := hR₃.exec_at h₃ hb₃ hw (i := 2) (by omega) (by decide +kernel)
  have r9 := call_set hP he₂ rfl rfl rfl rfl rfl rfl rfl rfl rfl rfl (by decide +kernel)
    (by decide) (by rw [hc]; exact Launch.sreg_bound hL k _ _)
  rw [hc] at r9
  have r8₅ : g₅.regs 8 = _ :=
    (exec_regs he₂ (r := 8) (by decide +kernel)).trans
      ((hK₂ 8 fun j _ _ _ => by omega).trans r8)
  have k3₅ : g₅.regs 3 = f.regs 3 :=
    (exec_regs he₂ (r := 3) (by decide +kernel)).trans
      ((hK₂ 3 fun j _ _ _ => by omega).trans k3₃)
  have k0₅ : g₅.regs 0 = f.regs 0 :=
    (exec_regs he₂ (r := 0) (by decide +kernel)).trans
      ((hK₂ 0 fun j _ _ _ => by omega).trans k0₃)
  -- statement 3, `%10 = and i32 %9, 127`
  have hb₅ : g₅.fn.blocks.find? (·.label == g₅.label) = some entryB := by
    rw [hfn₅, hl₅]; exact hb₃
  obtain ⟨t₆, m₆, g₆, t₇, m₇, g₇, hS₃, -, -, -, -, hs₃, h₇, hfn₇, hl₇, hp₇, ⟨_, he₃⟩, hR₇,
    hK₃⟩ := hR₅.exec_at h₅ hb₅ hw (i := 3) (by omega) (by decide +kernel)
  have hand := and_mod {} (lt_trans htid (by decide))
  have r10 := bin_set he₃ rfl rfl rfl (evalV_loc ((hK₃ 9 fun j _ _ _ => by omega).trans r9)) rfl
    (by rw [hP]; exact hand)
  have r8₇ : g₇.regs 8 = _ :=
    (exec_regs he₃ (r := 8) (by decide +kernel)).trans
      ((hK₃ 8 fun j _ _ _ => by omega).trans r8₅)
  have r9₇ : g₇.regs 9 = _ :=
    (exec_regs he₃ (r := 9) (by decide +kernel)).trans
      ((hK₃ 9 fun j _ _ _ => by omega).trans r9)
  have k3₇ : g₇.regs 3 = f.regs 3 :=
    (exec_regs he₃ (r := 3) (by decide +kernel)).trans
      ((hK₃ 3 fun j _ _ _ => by omega).trans k3₅)
  have k0₇ : g₇.regs 0 = f.regs 0 :=
    (exec_regs he₃ (r := 0) (by decide +kernel)).trans
      ((hK₃ 0 fun j _ _ _ => by omega).trans k0₅)
  -- statement 4, `%11 = or disjoint i32 %8, %10`
  have hb₇ : g₇.fn.blocks.find? (·.label == g₇.label) = some entryB := by
    rw [hfn₇, hl₇]; exact hb₅
  obtain ⟨t₈, m₈, g₈, t₉, m₉, g₉, hS₄, -, -, -, -, hs₄, h₉, hfn₉, hl₉, hp₉, ⟨_, he₄⟩, hR₉,
    hK₄⟩ := hR₇.exec_at h₇ hb₇ hw (i := 4) (by omega) (by decide +kernel)
  have hor := intBin_or_ofNat (w := 32) (k := 10) { disjoint := true }
    (Nat.dvd_mul_left (2 ^ 10) ((L.env k).sreg .ctaid .x))
    (lt_of_lt_of_le (Nat.mod_lt ((L.env k).sreg .tid .x) (by decide : 0 < 128)) (by decide))
    (by omega)
  have r11 := bin_set he₄ rfl rfl rfl (evalV_loc ((hK₄ 8 fun j _ _ _ => by omega).trans r8₇))
    (evalV_loc ((hK₄ 10 fun j _ _ _ => by omega).trans r10))
    (by rw [hP]; exact hor)
  have r8₉ : g₉.regs 8 = _ :=
    (exec_regs he₄ (r := 8) (by decide +kernel)).trans
      ((hK₄ 8 fun j _ _ _ => by omega).trans r8₇)
  have r9₉ : g₉.regs 9 = _ :=
    (exec_regs he₄ (r := 9) (by decide +kernel)).trans
      ((hK₄ 9 fun j _ _ _ => by omega).trans r9₇)
  have k3₉ : g₉.regs 3 = f.regs 3 :=
    (exec_regs he₄ (r := 3) (by decide +kernel)).trans
      ((hK₄ 3 fun j _ _ _ => by omega).trans k3₇)
  have k0₉ : g₉.regs 0 = f.regs 0 :=
    (exec_regs he₄ (r := 0) (by decide +kernel)).trans
      ((hK₄ 0 fun j _ _ _ => by omega).trans k0₇)
  exact ⟨t₉, m₉, g₉, hS₀.trans_step hs₀ (hS₁.trans_step hs₁ (hS₂.trans_step hs₂
      (hS₃.trans_step hs₃ (hS₄.trans_step hs₄ (.refl _ _))))), h₉,
    hfn₉.trans (hfn₇.trans (hfn₅.trans (hfn₃.trans (hfn₁.trans hfn)))),
    hl₉.trans (hl₇.trans (hl₅.trans (hl₃.trans (hl₁.trans hl)))), hp₉, hR₉, r8₉, r9₉, r11, k3₉, k0₉⟩

open MojoProof.Sem MojoProof.Sym in
/-- **To the offset of guard `j` of vadd_b1024.ll's entry block**, for every `j < 8`, with
`entry_walk`'s premises: the steps from `t` reach a frame `G` of the block at statement `5 + j`
(for `j < 7`) or 13 (for `j = 7`), from which the run goes on, holding at `%(11 + j)` (for
`j < 7`: statements 5 to 10, `or disjoint` of `%11` with `128 j`, `intBin_or_low`) or at `%19`
(for `j = 7`: statement 11, `or disjoint` of `%9` with `%8`, `intBin_or_low`, and statement 12,
`or` of `%18` with 896, `intBin_or_ones`, for every `tid.x` below 1024) the 32-bit word of
`ctaid.x * 2^10 + tid.x % 128 + 128 j`, and at `%3` and `%0` `f`'s values. One kernel's guard
proof: the statements' positions and registers are vadd_b1024.ll's. -/
private theorem off_walk {c : Ctx} {L : Launch} {k : Nat} {t t' : Thread} {m m' : Mem}
    {w : List Nat} {f : Frame} {rest : List Frame} {j : Nat}
    (hL : L.Valid) (hc : c.env = L.env k) (hP : c.prog = vadd1024.prog)
    (hcta : (L.env k).sreg .ctaid .x < 2 ^ 21) (hj : j < 8)
    (h : FrameSteps c t m w t' m') (hf : t.frames = f :: rest) (hfn : f.fn = vadd1024.fn_0)
    (hl : f.label = 6) (hp0 : f.pc = 0) (hw : w.tail ≠ []) :
    ∃ tG mG G, Steps c t m tG mG ∧ tG.frames = G :: rest ∧ G.fn = vadd1024.fn_0 ∧
      G.label = 6 ∧ G.pc = (if j < 7 then 5 + j else 13) ∧ FrameSteps c tG mG w t' m' ∧
      G.regs (if j < 7 then 11 + j else 19) = some (.bits 32 (BitVec.ofNat 32
        ((L.env k).sreg .ctaid .x * 2 ^ 10 + (L.env k).sreg .tid .x % 128 + 128 * j))) ∧
      G.regs 3 = f.regs 3 ∧ G.regs 0 = f.regs 0 := by
  obtain ⟨t₉, m₉, g₉, hS₉, h₉, hfn₉, hl₉, hp₉, hR₉, r8, r9, r11, k3₉, k0₉⟩ :=
    entry_walk hL hc hP hcta h hf hfn hl hp0 hw
  have hb₉ : g₉.fn.blocks.find? (·.label == g₉.label) = some entryB := by rw [hfn₉, hl₉]; rfl
  have htid := (Launch.sreg_lt hL k .x).1
  have hsz : 21 ≤ entryB.stmts.size := by decide +kernel
  have hn : ∀ i (hi : i < entryB.stmts.size), 5 ≤ i → i < 11 →
      entryB.stmts[i].res ≠ some 11 ∧ entryB.stmts[i].res ≠ some 9 ∧
        entryB.stmts[i].res ≠ some 8 ∧ entryB.stmts[i].res ≠ some 3 ∧
          entryB.stmts[i].res ≠ some 0 := by decide +kernel
  obtain rfl | ⟨hj1, hj7⟩ | rfl : j = 0 ∨ (1 ≤ j ∧ j < 7) ∨ j = 7 := by omega
  · refine ⟨t₉, m₉, g₉, hS₉, h₉, hfn₉, hl₉, by rw [ite_eq_left (by decide)]; exact hp₉, hR₉, ?_,
      k3₉, k0₉⟩
    simp only [show (0 : Nat) < 7 from by decide, ite_true, Nat.mul_zero, Nat.add_zero]
    exact r11
  · -- statement `4 + j`, `%(11 + j) = or disjoint i32 %11, 128 j`
    obtain ⟨t₁, m₁, g₁, t₂, m₂, g₂, hS₁, -, -, -, -, hs₁, h₂, hfn₂, hl₂, hp₂, ⟨_, he⟩, hR₂,
      hK⟩ := hR₉.exec_at h₉ hb₉ hw (i := 4 + j) (by omega) (by omega)
    have hst : (entryB.stmts[4 + j]'(by omega)).inst =
          .bin .or { disjoint := true } (.int 32) (.loc 11) (.int (Int.ofNat (128 * j))) ∧
        (entryB.stmts[4 + j]'(by omega)).res = some (11 + j) ∧
        (entryB.stmts[4 + j]'(by omega)).checkMd = .ok () := by
      interval_cases j <;> exact ⟨rfl, rfl, rfl⟩
    have hor := intBin_or_low (w := 32) (c := (L.env k).sreg .ctaid .x) (K := 10)
      (t := (L.env k).sreg .tid .x % 128) (k := 7) (b := 128 * j) { disjoint := true }
      (by omega) (Nat.dvd_mul_right 128 j) (by omega) (by omega)
    have r := bin_set he hst.2.2 hst.1 hst.2.1
      (evalV_loc ((hK 11 fun i hi _ h2 => (hn i hi (by omega) (by omega)).1).trans r11))
      (evalV_int_ofNat _ 32 (128 * j)) (by rw [hP]; exact hor)
    refine ⟨t₂, m₂, g₂, hS₉.trans (hS₁.trans_step hs₁ (.refl _ _)), h₂, hfn₂.trans hfn₉,
      hl₂.trans hl₉, by rw [ite_eq_left hj7]; omega, hR₂, by rw [ite_eq_left hj7]; exact r, ?_, ?_⟩
    · exact (exec_regs he (r := 3) fun h0 =>
        absurd (Option.some.inj (hst.2.1.symm.trans h0)) (by omega)).trans
        ((hK 3 fun i hi _ h2 => (hn i hi (by omega) (by omega)).2.2.2.1).trans k3₉)
    · exact (exec_regs he (r := 0) fun h0 =>
        absurd (Option.some.inj (hst.2.1.symm.trans h0)) (by omega)).trans
        ((hK 0 fun i hi _ h2 => (hn i hi (by omega) (by omega)).2.2.2.2).trans k0₉)
  · -- statement 11, `%18 = or disjoint i32 %9, %8`
    obtain ⟨t₁, m₁, g₁, t₂, m₂, g₂, hS₁, -, -, -, -, hs₁, h₂, hfn₂, hl₂, hp₂, ⟨_, he₁⟩, hR₂,
      hK₁⟩ := hR₉.exec_at h₉ hb₉ hw (i := 11) (by omega) (by decide +kernel)
    have hor₁ := intBin_or_low (w := 32) (c := 0) (K := 31) (t := (L.env k).sreg .tid .x)
      (k := 10) (b := (L.env k).sreg .ctaid .x * 2 ^ 10) { disjoint := true } (by omega)
      (Nat.dvd_mul_left _ _) (by omega) (by omega)
    rw [Nat.zero_mul, Nat.zero_add] at hor₁
    have r18 := bin_set he₁ rfl rfl rfl
      (evalV_loc ((hK₁ 9 fun i hi _ h2 => (hn i hi (by omega) h2).2.1).trans r9))
      (evalV_loc ((hK₁ 8 fun i hi _ h2 => (hn i hi (by omega) h2).2.2.1).trans r8))
      (by rw [hP]; exact hor₁)
    rw [Nat.add_comm ((L.env k).sreg .tid .x)] at r18
    -- statement 12, `%19 = or i32 %18, 896`
    have hb₂ : g₂.fn.blocks.find? (·.label == g₂.label) = some entryB := by
      rw [hfn₂, hl₂]; exact hb₉
    obtain ⟨t₃, m₃, g₃, t₄, m₄, g₄, hS₃, -, -, -, -, hs₃, h₄, hfn₄, hl₄, hp₄, ⟨_, he₂⟩, hR₄,
      hK₂⟩ := hR₂.exec_at h₂ hb₂ hw (i := 12) (by omega) (by decide +kernel)
    have hor₂ := intBin_or_ones (w := 32) (c := (L.env k).sreg .ctaid .x) (K := 10)
      (t := (L.env k).sreg .tid .x) (k := 7) {} rfl (by decide) htid
    have r19 := bin_set he₂ rfl rfl rfl
      (evalV_loc ((hK₂ 18 fun i _ h1 h2 => by omega).trans r18)) (evalV_int_ofNat _ 32 896)
      (by rw [hP]; exact hor₂)
    have k3 : g₄.regs 3 = f.regs 3 :=
      (exec_regs he₂ (r := 3) (by decide +kernel)).trans ((hK₂ 3 fun i _ _ _ => by omega).trans
        ((exec_regs he₁ (r := 3) (by decide +kernel)).trans
          ((hK₁ 3 fun i hi _ h2 => (hn i hi (by omega) h2).2.2.2.1).trans k3₉)))
    have k0 : g₄.regs 0 = f.regs 0 :=
      (exec_regs he₂ (r := 0) (by decide +kernel)).trans ((hK₂ 0 fun i _ _ _ => by omega).trans
        ((exec_regs he₁ (r := 0) (by decide +kernel)).trans
          ((hK₁ 0 fun i hi _ h2 => (hn i hi (by omega) h2).2.2.2.2).trans k0₉)))
    refine ⟨t₄, m₄, g₄, hS₉.trans (hS₁.trans_step hs₁ (hS₃.trans_step hs₃ (.refl _ _))), h₄,
      hfn₄.trans (hfn₂.trans hfn₉), hl₄.trans (hl₂.trans hl₉), hp₄, hR₄, ?_, k3, k0⟩
    exact r19

open MojoProof.Sem MojoProof.Sym in
/-- **vadd_b1024.ll's guards `%20` to `%27` are the launch's comparisons of the thread's offsets
against the argument `%3`**: for every guard `j < 8`, valid launch `L`, thread number `k`,
context `c` at the environment `L.env k` running vadd_b1024.ll's program, with block index
`ctaid.x` below `2^21`, and every run `FrameSteps c t m w t' m'` of one frame from frames
`f :: rest` whose top frame is at the kernel's entry (block 6, position 0), and block `v` that the
run takes after its first, whose one predecessor `u` ends in
`br i1 %(20 + j), label %v, label %e` with `e` another label: the steps from `t` reach the
`icmp`, statement `13 + j` of block 6 (`Func.stmtAt`), at a frame `f₂` of the kernel holding at
its first operand (`%(11 + j)` for `j < 7`, `%19` for `j = 7`) the 32-bit word of the offset
`ctaid.x * 2^10 + tid.x % 128 + 128 j` at `L.env k` (`off_walk`) and at `%3` the entry frame's
value `vb`; the step sets `%(20 + j)` to the `icmpV .slt` of that word and `vb`, a word `r` with
bit 0 set, and a run of one frame reaches
`v`'s entry after its `phi`s holding `r` at `%(20 + j)`, from which the run goes on
(`guard_icmp_fn`). The bound on `ctaid.x` keeps the offsets below `2^31`, so their words
are the offsets as signed numbers: a restriction of the kernel, whose offsets are 32-bit words,
past which an entered guard does not give the offset below `n` (`vadd1024_guard_grid`). `tid.x`
has the launch's bound alone (below 1024): `%19`, `or` of `ctaid.x * 2^10 + tid.x` with 896, not
`disjoint`, sets bits 7 to 9, so it is the offset for every such `tid.x` (`intBin_or_ones`). One
kernel's guard proof: the positions, registers and eight cases are vadd_b1024.ll's, each guard's
statements by `interval_cases`; the word lemmas are for every width. -/
theorem guard_at_stmt {c : Ctx} {L : Launch} {k : Nat} {t t' : Thread} {m m' : Mem}
    {w : List Nat} {f : Frame} {rest : List Frame} {b' : MojoProof.LLVM.Block} {j u v e : Nat}
    (hL : L.Valid) (hc : c.env = L.env k) (hP : c.prog = vadd1024.prog)
    (hcta : (L.env k).sreg .ctaid .x < 2 ^ 21) (hj : j < 8)
    (h : FrameSteps c t m w t' m') (hf : t.frames = f :: rest) (hfn : f.fn = vadd1024.fn_0)
    (hl : f.label = 6) (hp0 : f.pc = 0)
    (hu : vadd1024.fn_0.blocks.find? (·.label == u) = some b')
    (hT : b'.term = .condBr (.loc (20 + j)) v e) (hne : v ≠ e)
    (hp : ∀ a, vadd1024.fn_0.Edge a v → a = u) (hv : v ∈ w.tail) :
    ∃ t₂ m₂ f₂ t₃ m₃ f₃, Steps c t m t₂ m₂ ∧ t₂.frames = f₂ :: rest ∧ f₂.fn = vadd1024.fn_0 ∧
      f₂.label = 6 ∧ f₂.pc = 13 + j ∧ vadd1024.fn_0.stmtAt 6 (13 + j) = some ⟨some (20 + j),
        .icmp .slt (.int 32) (.loc (if j < 7 then 11 + j else 19)) (.loc 3), []⟩ ∧
      step c t₂ m₂ = .ok (.next t₃ m₃) ∧ t₃.frames = f₃ :: rest ∧
      f₂.regs (if j < 7 then 11 + j else 19) = some (.bits 32 (BitVec.ofNat 32
        ((L.env k).sreg .ctaid .x * 2 ^ 10 + (L.env k).sreg .tid .x % 128 + 128 * j))) ∧
      f₂.regs 3 = f.regs 3 ∧ ∃ vb r, f.regs 3 = some vb ∧
        icmpV c.prog.layout m₂ .slt (.int 32) (.bits 32 (BitVec.ofNat 32
          ((L.env k).sreg .ctaid .x * 2 ^ 10 + (L.env k).sreg .tid .x % 128 + 128 * j))) vb =
          .ok r ∧ f₃.regs (20 + j) = some r ∧
        (∃ (z : Nat) (bv : BitVec z), r = .bits z bv ∧ bv.getLsbD 0 = true) ∧
        ∃ w₀ w' t₁ m₁ f₁, w = w₀ ++ u :: v :: w' ∧ FrameSteps c t₃ m₃ (w₀ ++ [u, v]) t₁ m₁ ∧
          t₁.frames = f₁ :: rest ∧ f₁.fn = vadd1024.fn_0 ∧ f₁.label = v ∧
          f₁.pc = phiCount vadd1024.fn_0 v ∧ FrameSteps c t₁ m₁ (v :: w') t' m' ∧
          f₁.regs (20 + j) = some r := by
  have hw : w.tail ≠ [] := by
    intro h0
    rw [h0] at hv
    cases hv
  obtain ⟨tG, mG, G, hSG, hG, hfnG, hlG, hpG, hRG, rG, k3G, -⟩ :=
    off_walk hL hc hP hcta hj h hf hfn hl hp0 hw
  have hbG : G.fn.blocks.find? (·.label == G.label) = some entryB := by rw [hfnG, hlG]; rfl
  have hsz : 13 + j < entryB.stmts.size := by
    have : 21 ≤ entryB.stmts.size := by decide +kernel
    omega
  have hres : (entryB.stmts[13 + j]'hsz).res = some (20 + j) := by interval_cases j <;> rfl
  have hI : (entryB.stmts[13 + j]'hsz).inst =
      .icmp .slt (.int 32) (.loc (if j < 7 then 11 + j else 19)) (.loc 3) := by
    interval_cases j <;> rfl
  have hst : vadd1024.fn_0.stmtAt 6 (13 + j) = some ⟨some (20 + j),
      .icmp .slt (.int 32) (.loc (if j < 7 then 11 + j else 19)) (.loc 3), []⟩ := by
    unfold MojoProof.LLVM.Func.stmtAt
    rw [show vadd1024.fn_0.blocks.find? (·.label == 6) = some entryB from rfl]
    interval_cases j <;> rfl
  obtain ⟨t₂, m₂, f₂, t₃, m₃, f₃, hS, h₂, hfn₂, hl₂, hp₂, hs, h₃, hK, va, vb, r, ha, hb, hr, hx,
    hbit, w₀, w', t₁, m₁, f₁, hw', hP', h₁, hfn₁, hl₁, hp₁, hR', hk'⟩ :=
    guard_icmp_fn hRG hG hfnG hbG (i := 13 + j) hsz (by rw [hpG]; split <;> omega) hres hI
      hu hT hne hp hv
  have hn : ∀ j < 8, ∀ i (hi : i < entryB.stmts.size), (if j < 7 then 5 + j else 13) ≤ i →
      i < 13 + j → entryB.stmts[i].res ≠ some (if j < 7 then 11 + j else 19) ∧
        entryB.stmts[i].res ≠ some 3 := by decide +kernel
  have r' : f₂.regs (if j < 7 then 11 + j else 19) = _ :=
    (hK _ fun i hi h1 h2 => (hn j hj i hi (by rw [← hpG]; exact h1) h2).1).trans rG
  have k3 : f₂.regs 3 = f.regs 3 :=
    (hK 3 fun i hi h1 h2 => (hn j hj i hi (by rw [← hpG]; exact h1) h2).2).trans k3G
  obtain rfl := Except.ok.inj ((evalV_loc (t := .int 32) r').symm.trans ha)
  exact ⟨t₂, m₂, f₂, t₃, m₃, f₃, hSG.trans hS, h₂, hfn₂, hl₂.trans hlG, hp₂, hst, hs, h₃, r', k3,
    vb, r, k3.symm.trans (Kernel.evalV_loc_inv hb), hr, hx, hbit, w₀, w', t₁, m₁, f₁, hw', hP', h₁,
    hfn₁, hl₁, hp₁, hR', hk'⟩

open MojoProof.Sem MojoProof.Sym in
/-- `guard_at_stmt` without `f₂`'s function and the statement. -/
theorem vadd1024_guard_at {c : Ctx} {L : Launch} {k : Nat} {t t' : Thread} {m m' : Mem}
    {w : List Nat} {f : Frame} {rest : List Frame} {b' : MojoProof.LLVM.Block} {j u v e : Nat}
    (hL : L.Valid) (hc : c.env = L.env k) (hP : c.prog = vadd1024.prog)
    (hcta : (L.env k).sreg .ctaid .x < 2 ^ 21) (hj : j < 8)
    (h : FrameSteps c t m w t' m') (hf : t.frames = f :: rest) (hfn : f.fn = vadd1024.fn_0)
    (hl : f.label = 6) (hp0 : f.pc = 0)
    (hu : vadd1024.fn_0.blocks.find? (·.label == u) = some b')
    (hT : b'.term = .condBr (.loc (20 + j)) v e) (hne : v ≠ e)
    (hp : ∀ a, vadd1024.fn_0.Edge a v → a = u) (hv : v ∈ w.tail) :
    ∃ t₂ m₂ f₂ t₃ m₃ f₃, Steps c t m t₂ m₂ ∧ t₂.frames = f₂ :: rest ∧ f₂.label = 6 ∧
      f₂.pc = 13 + j ∧ step c t₂ m₂ = .ok (.next t₃ m₃) ∧ t₃.frames = f₃ :: rest ∧
      f₂.regs (if j < 7 then 11 + j else 19) = some (.bits 32 (BitVec.ofNat 32
        ((L.env k).sreg .ctaid .x * 2 ^ 10 + (L.env k).sreg .tid .x % 128 + 128 * j))) ∧
      f₂.regs 3 = f.regs 3 ∧ ∃ vb r, f.regs 3 = some vb ∧
        icmpV c.prog.layout m₂ .slt (.int 32) (.bits 32 (BitVec.ofNat 32
          ((L.env k).sreg .ctaid .x * 2 ^ 10 + (L.env k).sreg .tid .x % 128 + 128 * j))) vb =
          .ok r ∧ f₃.regs (20 + j) = some r ∧
        (∃ (z : Nat) (bv : BitVec z), r = .bits z bv ∧ bv.getLsbD 0 = true) ∧
        ∃ w₀ w' t₁ m₁ f₁, w = w₀ ++ u :: v :: w' ∧ FrameSteps c t₃ m₃ (w₀ ++ [u, v]) t₁ m₁ ∧
          t₁.frames = f₁ :: rest ∧ f₁.fn = vadd1024.fn_0 ∧ f₁.label = v ∧
          f₁.pc = phiCount vadd1024.fn_0 v ∧ FrameSteps c t₁ m₁ (v :: w') t' m' ∧
          f₁.regs (20 + j) = some r := by
  obtain ⟨t₂, m₂, f₂, t₃, m₃, f₃, hS, h₂, -, hl, hp, -, r⟩ :=
    guard_at_stmt hL hc hP hcta hj h hf hfn hl hp0 hu hT hne hp hv
  exact ⟨t₂, m₂, f₂, t₃, m₃, f₃, hS, h₂, hl, hp, r⟩

open MojoProof.Sem MojoProof.Sym in
-- `vadd1024_guard_at`'s statement at commit 30b7971c, with the premise `h7` (`tid.x < 128` at
-- `j = 7`), which its statement at 7c247bb5 (the theorem above) drops: its instance at every such
-- `h7`
example {c : Ctx} {L : Launch} {k : Nat} {t t' : Thread} {m m' : Mem}
    {w : List Nat} {f : Frame} {rest : List Frame} {b' : MojoProof.LLVM.Block} {j u v e : Nat}
    (hL : L.Valid) (hc : c.env = L.env k) (hP : c.prog = vadd1024.prog)
    (hcta : (L.env k).sreg .ctaid .x < 2 ^ 21) (hj : j < 8)
    (h7 : j = 7 → (L.env k).sreg .tid .x < 128)
    (h : FrameSteps c t m w t' m') (hf : t.frames = f :: rest) (hfn : f.fn = vadd1024.fn_0)
    (hl : f.label = 6) (hp0 : f.pc = 0)
    (hu : vadd1024.fn_0.blocks.find? (·.label == u) = some b')
    (hT : b'.term = .condBr (.loc (20 + j)) v e) (hne : v ≠ e)
    (hp : ∀ a, vadd1024.fn_0.Edge a v → a = u) (hv : v ∈ w.tail) :
    ∃ t₂ m₂ f₂ t₃ m₃ f₃, Steps c t m t₂ m₂ ∧ t₂.frames = f₂ :: rest ∧ f₂.label = 6 ∧
      f₂.pc = 13 + j ∧ step c t₂ m₂ = .ok (.next t₃ m₃) ∧ t₃.frames = f₃ :: rest ∧
      f₂.regs (if j < 7 then 11 + j else 19) = some (.bits 32 (BitVec.ofNat 32
        ((L.env k).sreg .ctaid .x * 2 ^ 10 + (L.env k).sreg .tid .x % 128 + 128 * j))) ∧
      f₂.regs 3 = f.regs 3 ∧ ∃ vb r, f.regs 3 = some vb ∧
        icmpV c.prog.layout m₂ .slt (.int 32) (.bits 32 (BitVec.ofNat 32
          ((L.env k).sreg .ctaid .x * 2 ^ 10 + (L.env k).sreg .tid .x % 128 + 128 * j))) vb =
          .ok r ∧ f₃.regs (20 + j) = some r ∧
        (∃ (z : Nat) (bv : BitVec z), r = .bits z bv ∧ bv.getLsbD 0 = true) ∧
        ∃ w₀ w' t₁ m₁ f₁, w = w₀ ++ u :: v :: w' ∧ FrameSteps c t₃ m₃ (w₀ ++ [u, v]) t₁ m₁ ∧
          t₁.frames = f₁ :: rest ∧ f₁.fn = vadd1024.fn_0 ∧ f₁.label = v ∧
          f₁.pc = phiCount vadd1024.fn_0 v ∧ FrameSteps c t₁ m₁ (v :: w') t' m' ∧
          f₁.regs (20 + j) = some r :=
  (fun _ => vadd1024_guard_at hL hc hP hcta hj h hf hfn hl hp0 hu hT hne hp hv) h7

open MojoProof.Sem MojoProof.Sym in
/-- **vadd_b1024.ll's first guard `%20` is the launch's comparison of the thread's offset against
the argument `%3`**: `vadd1024_guard_at` at `j = 0`, for every valid launch `L`, thread `k`,
context `c` at `L.env k` running vadd_b1024.ll's program with `ctaid.x` below `2^21`, run of one
frame from the kernel's entry and block `v` entered from `u`'s `br i1 %20`: the frame `f₂` at the
`icmp`, statement 13, holds at `%11` the word of `ctaid.x * 2^10 + tid.x % 128` and at `%3` the
entry frame's value `vb`, and `%20` is set to their `icmpV .slt`, a word with bit 0 set, at
`v`'s entry. -/
theorem vadd1024_guard_launch {c : Ctx} {L : Launch} {k : Nat} {t t' : Thread} {m m' : Mem}
    {w : List Nat} {f : Frame} {rest : List Frame} {b' : MojoProof.LLVM.Block} {u v e : Nat}
    (hL : L.Valid) (hc : c.env = L.env k) (hP : c.prog = vadd1024.prog)
    (hcta : (L.env k).sreg .ctaid .x < 2 ^ 21)
    (h : FrameSteps c t m w t' m') (hf : t.frames = f :: rest) (hfn : f.fn = vadd1024.fn_0)
    (hl : f.label = 6) (hp0 : f.pc = 0)
    (hu : vadd1024.fn_0.blocks.find? (·.label == u) = some b')
    (hT : b'.term = .condBr (.loc 20) v e) (hne : v ≠ e)
    (hp : ∀ a, vadd1024.fn_0.Edge a v → a = u) (hv : v ∈ w.tail) :
    ∃ t₂ m₂ f₂ t₃ m₃ f₃, Steps c t m t₂ m₂ ∧ t₂.frames = f₂ :: rest ∧ f₂.label = 6 ∧
      f₂.pc = 13 ∧ step c t₂ m₂ = .ok (.next t₃ m₃) ∧ t₃.frames = f₃ :: rest ∧
      f₂.regs 11 = some (.bits 32 (BitVec.ofNat 32
        ((L.env k).sreg .ctaid .x * 2 ^ 10 + (L.env k).sreg .tid .x % 128))) ∧
      f₂.regs 3 = f.regs 3 ∧ ∃ vb r, f.regs 3 = some vb ∧
        icmpV c.prog.layout m₂ .slt (.int 32) (.bits 32 (BitVec.ofNat 32
          ((L.env k).sreg .ctaid .x * 2 ^ 10 + (L.env k).sreg .tid .x % 128))) vb = .ok r ∧
        f₃.regs 20 = some r ∧
        (∃ (z : Nat) (bv : BitVec z), r = .bits z bv ∧ bv.getLsbD 0 = true) ∧
        ∃ w₀ w' t₁ m₁ f₁, w = w₀ ++ u :: v :: w' ∧ FrameSteps c t₃ m₃ (w₀ ++ [u, v]) t₁ m₁ ∧
          t₁.frames = f₁ :: rest ∧ f₁.fn = vadd1024.fn_0 ∧ f₁.label = v ∧
          f₁.pc = phiCount vadd1024.fn_0 v ∧ FrameSteps c t₁ m₁ (v :: w') t' m' ∧
          f₁.regs 20 = some r := by
  obtain ⟨t₂, m₂, f₂, t₃, m₃, f₃, hS, h₂, -, hl, hp, -, r⟩ :=
    guard_at_stmt (j := 0) hL hc hP hcta (by decide) h hf hfn hl hp0 hu hT hne hp hv
  simp only [show (0 : Nat) < 7 from by decide, ite_true, Nat.mul_zero, Nat.add_zero] at hp r
  exact ⟨t₂, m₂, f₂, t₃, m₃, f₃, hS, h₂, hl, hp, r⟩

open MojoProof.Sem MojoProof.Sym in
/-- **At vadd_b1024.ll's start, each thread is at the kernel's entry with the launch's argument at
`%3`**: for every launch `L`, argument values `args` with `v` at position 3, memory, address
choice and oracle whose start (`Grid.start`) gives grid `g`, and thread `k` of `g`: the thread
has one frame `f`, of the kernel, at its entry (block 6, position 0), holding `v` at `%3`
(`Grid.start_thread`, `Grid.start_scalar`: the parameter `i32 %3` has no attribute). -/
theorem vadd1024_start {L : Launch} {args : List Val} {m : Mem} {ch : Nat → Nat}
    {ω : Nat → Nat → Nat} {g : Grid} {cs : Nat → Ctx}
    (hs : Grid.start vadd1024.prog vadd1024.fn_0 L args m ch ω = .ok (g, cs)) {k : Nat}
    (hk : k < g.threads.size) {v : Val} (hv : args[3]? = some v) :
    ∃ f, (Grid.thread g k).frames = [f] ∧ f.fn = vadd1024.fn_0 ∧ f.label = 6 ∧ f.pc = 0 ∧
      f.regs 3 = some v := by
  obtain ⟨f, hgt, hfn, hl, hpc, -⟩ := Grid.start_thread hs hk
  have hf : (Grid.thread g k).frames = [f] := by rw [hgt]
  exact ⟨f, hf, hfn, Option.some.inj (hl.symm.trans rfl), hpc,
    Grid.start_scalar hs hk hf (i := 3) rfl rfl rfl rfl hv fun _ _ => rfl⟩

open MojoProof.Sem MojoProof.Sym in
/-- **vadd_b1024.ll's guarded blocks are entered with the thread's offset below the launch's
argument `n`**: for every valid launch `L` whose start (`Grid.start`), with arguments holding the
32-bit word of `n < 2^31` at position 3, gives grid `g` and contexts `cs`, thread `k` of `g` with
block index `ctaid.x` below `2^21`, guard `j < 8`, run
`FrameSteps (cs k) (Grid.thread g k) m w t' m'` of the thread's frame and block `v` that the run
takes after its first, whose one predecessor `u` ends in `br i1 %(20 + j), label %v, label %e`
with `e` another label: the offset `ctaid.x * 2^10 + tid.x % 128 + 128 j` is below `n`, and the
steps from the thread reach its one frame `f₂` of the kernel at the guard's `icmp`, statement
`13 + j` of block 6 (`Func.stmtAt`: `icmp slt` of `%(11 + j)`, `%19` at `j = 7`, and `%3` into
`%(20 + j)`), then that statement's step and, by a run of one frame, `v`'s entry after its
`phi`s, from which the run goes on (`vadd1024_start`, `guard_at_stmt`, `icmpV_slt_lt`). One
kernel's guard proof (`guard_at_stmt`). -/
theorem guard_lt_stmt {L : Launch} {args : List Val} {m₀ : Mem} {ch : Nat → Nat}
    {ω : Nat → Nat → Nat} {g : Grid} {cs : Nat → Ctx}
    (hs : Grid.start vadd1024.prog vadd1024.fn_0 L args m₀ ch ω = .ok (g, cs)) (hL : L.Valid)
    {n : Nat} (hn : args[3]? = some (.bits 32 (BitVec.ofNat 32 n))) (hn31 : n < 2 ^ 31)
    {k : Nat} (hk : k < g.threads.size) (hcta : (L.env k).sreg .ctaid .x < 2 ^ 21) {j : Nat}
    (hj : j < 8) {m m' : Mem} {w : List Nat}
    {t' : Thread} {b' : MojoProof.LLVM.Block} {u v e : Nat}
    (h : FrameSteps (cs k) (Grid.thread g k) m w t' m')
    (hu : vadd1024.fn_0.blocks.find? (·.label == u) = some b')
    (hT : b'.term = .condBr (.loc (20 + j)) v e) (hne : v ≠ e)
    (hp : ∀ a, vadd1024.fn_0.Edge a v → a = u) (hv : v ∈ w.tail) :
    (L.env k).sreg .ctaid .x * 2 ^ 10 + (L.env k).sreg .tid .x % 128 + 128 * j < n ∧
      ∃ t₂ m₂ f₂ t₃ m₃ w₀ w' t₁ m₁ f₁, Steps (cs k) (Grid.thread g k) m t₂ m₂ ∧
        t₂.frames = [f₂] ∧ f₂.fn = vadd1024.fn_0 ∧ f₂.label = 6 ∧ f₂.pc = 13 + j ∧
        vadd1024.fn_0.stmtAt 6 (13 + j) = some ⟨some (20 + j),
          .icmp .slt (.int 32) (.loc (if j < 7 then 11 + j else 19)) (.loc 3), []⟩ ∧
        step (cs k) t₂ m₂ = .ok (.next t₃ m₃) ∧ w = w₀ ++ u :: v :: w' ∧
        FrameSteps (cs k) t₃ m₃ (w₀ ++ [u, v]) t₁ m₁ ∧ t₁.frames = [f₁] ∧ f₁.label = v ∧
        f₁.pc = phiCount vadd1024.fn_0 v ∧ FrameSteps (cs k) t₁ m₁ (v :: w') t' m' := by
  obtain ⟨f, hf, hfn, hl, hp0, h3⟩ := vadd1024_start hs hk hn
  obtain ⟨hP, -, hc, -⟩ := Grid.start_ctx hs k
  obtain ⟨t₂, m₂, f₂, t₃, m₃, f₃, hS, h₂, hfn₂, hl₂, hp₂, hst, hs₂, -, -, -, vb, r, hvb, hr, -,
    hbit, w₀, w', t₁, m₁, f₁, hw, hP', h₁, -, hl₁, hp₁, hR, -⟩ :=
    guard_at_stmt hL hc hP hcta hj h hf hfn hl hp0 hu hT hne hp hv
  obtain rfl := Option.some.inj (hvb.symm.trans h3)
  exact ⟨icmpV_slt_lt (by omega) (by omega) hr hbit, t₂, m₂, f₂, t₃, m₃, w₀, w', t₁, m₁, f₁, hS, h₂,
    hfn₂, hl₂, hp₂, hst, hs₂, hw, hP', h₁, hl₁, hp₁, hR⟩

open MojoProof.Sem MojoProof.Sym in
/-- `guard_lt_stmt` without the frame at the guard and its statement. -/
theorem vadd1024_guard_lt {L : Launch} {args : List Val} {m₀ : Mem} {ch : Nat → Nat}
    {ω : Nat → Nat → Nat} {g : Grid} {cs : Nat → Ctx}
    (hs : Grid.start vadd1024.prog vadd1024.fn_0 L args m₀ ch ω = .ok (g, cs)) (hL : L.Valid)
    {n : Nat} (hn : args[3]? = some (.bits 32 (BitVec.ofNat 32 n))) (hn31 : n < 2 ^ 31)
    {k : Nat} (hk : k < g.threads.size) (hcta : (L.env k).sreg .ctaid .x < 2 ^ 21) {j : Nat}
    (hj : j < 8) {m m' : Mem} {w : List Nat}
    {t' : Thread} {b' : MojoProof.LLVM.Block} {u v e : Nat}
    (h : FrameSteps (cs k) (Grid.thread g k) m w t' m')
    (hu : vadd1024.fn_0.blocks.find? (·.label == u) = some b')
    (hT : b'.term = .condBr (.loc (20 + j)) v e) (hne : v ≠ e)
    (hp : ∀ a, vadd1024.fn_0.Edge a v → a = u) (hv : v ∈ w.tail) :
    (L.env k).sreg .ctaid .x * 2 ^ 10 + (L.env k).sreg .tid .x % 128 + 128 * j < n ∧
      ∃ t₂ m₂ t₃ m₃ w₀ w' t₁ m₁ f₁, Steps (cs k) (Grid.thread g k) m t₂ m₂ ∧
        step (cs k) t₂ m₂ = .ok (.next t₃ m₃) ∧ w = w₀ ++ u :: v :: w' ∧
        FrameSteps (cs k) t₃ m₃ (w₀ ++ [u, v]) t₁ m₁ ∧ t₁.frames = [f₁] ∧ f₁.label = v ∧
        f₁.pc = phiCount vadd1024.fn_0 v ∧ FrameSteps (cs k) t₁ m₁ (v :: w') t' m' := by
  obtain ⟨hlt, t₂, m₂, f₂, t₃, m₃, w₀, w', t₁, m₁, f₁, hS, -, -, -, -, -, r⟩ :=
    guard_lt_stmt hs hL hn hn31 hk hcta hj h hu hT hne hp hv
  exact ⟨hlt, t₂, m₂, t₃, m₃, w₀, w', t₁, m₁, f₁, hS, r⟩

open MojoProof.Sem MojoProof.Sym in
-- `vadd1024_guard_lt`'s statement at commit 30b7971c, with the premise `h7` (`tid.x < 128` at
-- `j = 7`), which its statement at 7c247bb5 (the theorem above) drops: its instance at every such
-- `h7`
example {L : Launch} {args : List Val} {m₀ : Mem} {ch : Nat → Nat}
    {ω : Nat → Nat → Nat} {g : Grid} {cs : Nat → Ctx}
    (hs : Grid.start vadd1024.prog vadd1024.fn_0 L args m₀ ch ω = .ok (g, cs)) (hL : L.Valid)
    {n : Nat} (hn : args[3]? = some (.bits 32 (BitVec.ofNat 32 n))) (hn31 : n < 2 ^ 31)
    {k : Nat} (hk : k < g.threads.size) (hcta : (L.env k).sreg .ctaid .x < 2 ^ 21) {j : Nat}
    (hj : j < 8) (h7 : j = 7 → (L.env k).sreg .tid .x < 128) {m m' : Mem} {w : List Nat}
    {t' : Thread} {b' : MojoProof.LLVM.Block} {u v e : Nat}
    (h : FrameSteps (cs k) (Grid.thread g k) m w t' m')
    (hu : vadd1024.fn_0.blocks.find? (·.label == u) = some b')
    (hT : b'.term = .condBr (.loc (20 + j)) v e) (hne : v ≠ e)
    (hp : ∀ a, vadd1024.fn_0.Edge a v → a = u) (hv : v ∈ w.tail) :
    (L.env k).sreg .ctaid .x * 2 ^ 10 + (L.env k).sreg .tid .x % 128 + 128 * j < n ∧
      ∃ t₂ m₂ t₃ m₃ w₀ w' t₁ m₁ f₁, Steps (cs k) (Grid.thread g k) m t₂ m₂ ∧
        step (cs k) t₂ m₂ = .ok (.next t₃ m₃) ∧ w = w₀ ++ u :: v :: w' ∧
        FrameSteps (cs k) t₃ m₃ (w₀ ++ [u, v]) t₁ m₁ ∧ t₁.frames = [f₁] ∧ f₁.label = v ∧
        f₁.pc = phiCount vadd1024.fn_0 v ∧ FrameSteps (cs k) t₁ m₁ (v :: w') t' m' :=
  (fun _ => vadd1024_guard_lt hs hL hn hn31 hk hcta hj h hu hT hne hp hv) h7

open MojoProof.Sem MojoProof.Sym in
/-- **At every valid launch of at most `2^21` blocks along `x`, vadd_b1024.ll's guarded blocks
are entered with the thread's offset below the launch's argument `n`**: `guard_lt_stmt` at
every thread `k` of the started grid `g`, whose block index `ctaid.x` is below the grid's side
along `x` (`coord_lt`), for every valid launch `L` with `L.grid .x ≤ 2^21`, with
`guard_lt_stmt`'s other premises: the start (`Grid.start`) with the word of `n < 2^31` at
argument 3, a guard `j < 8`, a run of one frame from the thread's start and a block `v` entered
from `u`'s `br i1 %(20 + j)`; the conclusion is `guard_lt_stmt`'s (the offset below `n`, the
steps to the frame at the guard's `icmp`, statement `13 + j` of block 6, its step and the run to
`v`'s entry). The launch of `⌈n / 1024⌉` blocks of 128 threads, which gives each
of `n` elements one offset, is an instance (the first `example` below). Past the bound the
offsets' words wrap (the `example`s after it): at a launch of more than `2^21` blocks, block
`2^21`'s offsets are negative words, which `icmp slt` orders below `n`, and at one of more than
`2^22` block `2^22`'s words are block 0's: the kernel's behavior, its offsets being 32-bit words,
not a restriction of the proof. One kernel's guard proof (`guard_at_stmt`). -/
theorem guard_grid_stmt {L : Launch} {args : List Val} {m₀ : Mem} {ch : Nat → Nat}
    {ω : Nat → Nat → Nat} {g : Grid} {cs : Nat → Ctx}
    (hs : Grid.start vadd1024.prog vadd1024.fn_0 L args m₀ ch ω = .ok (g, cs)) (hL : L.Valid)
    (hg : L.grid .x ≤ 2 ^ 21) {n : Nat} (hn : args[3]? = some (.bits 32 (BitVec.ofNat 32 n)))
    (hn31 : n < 2 ^ 31) {k : Nat} (hk : k < g.threads.size) {j : Nat} (hj : j < 8)
    {m m' : Mem} {w : List Nat} {t' : Thread} {b' : MojoProof.LLVM.Block} {u v e : Nat}
    (h : FrameSteps (cs k) (Grid.thread g k) m w t' m')
    (hu : vadd1024.fn_0.blocks.find? (·.label == u) = some b')
    (hT : b'.term = .condBr (.loc (20 + j)) v e) (hne : v ≠ e)
    (hp : ∀ a, vadd1024.fn_0.Edge a v → a = u) (hv : v ∈ w.tail) :
    (L.env k).sreg .ctaid .x * 2 ^ 10 + (L.env k).sreg .tid .x % 128 + 128 * j < n ∧
      ∃ t₂ m₂ f₂ t₃ m₃ w₀ w' t₁ m₁ f₁, Steps (cs k) (Grid.thread g k) m t₂ m₂ ∧
        t₂.frames = [f₂] ∧ f₂.fn = vadd1024.fn_0 ∧ f₂.label = 6 ∧ f₂.pc = 13 + j ∧
        vadd1024.fn_0.stmtAt 6 (13 + j) = some ⟨some (20 + j),
          .icmp .slt (.int 32) (.loc (if j < 7 then 11 + j else 19)) (.loc 3), []⟩ ∧
        step (cs k) t₂ m₂ = .ok (.next t₃ m₃) ∧ w = w₀ ++ u :: v :: w' ∧
        FrameSteps (cs k) t₃ m₃ (w₀ ++ [u, v]) t₁ m₁ ∧ t₁.frames = [f₁] ∧ f₁.label = v ∧
        f₁.pc = phiCount vadd1024.fn_0 v ∧ FrameSteps (cs k) t₁ m₁ (v :: w') t' m' :=
  guard_lt_stmt hs hL hn hn31 hk (lt_of_lt_of_le (coord_lt _ (hL.grid_pos .x)) hg) hj h hu hT
    hne hp hv

open MojoProof.Sem MojoProof.Sym in
/-- `guard_grid_stmt` without the frame at the guard and its statement. -/
theorem vadd1024_guard_grid {L : Launch} {args : List Val} {m₀ : Mem} {ch : Nat → Nat}
    {ω : Nat → Nat → Nat} {g : Grid} {cs : Nat → Ctx}
    (hs : Grid.start vadd1024.prog vadd1024.fn_0 L args m₀ ch ω = .ok (g, cs)) (hL : L.Valid)
    (hg : L.grid .x ≤ 2 ^ 21) {n : Nat} (hn : args[3]? = some (.bits 32 (BitVec.ofNat 32 n)))
    (hn31 : n < 2 ^ 31) {k : Nat} (hk : k < g.threads.size) {j : Nat} (hj : j < 8)
    {m m' : Mem} {w : List Nat} {t' : Thread} {b' : MojoProof.LLVM.Block} {u v e : Nat}
    (h : FrameSteps (cs k) (Grid.thread g k) m w t' m')
    (hu : vadd1024.fn_0.blocks.find? (·.label == u) = some b')
    (hT : b'.term = .condBr (.loc (20 + j)) v e) (hne : v ≠ e)
    (hp : ∀ a, vadd1024.fn_0.Edge a v → a = u) (hv : v ∈ w.tail) :
    (L.env k).sreg .ctaid .x * 2 ^ 10 + (L.env k).sreg .tid .x % 128 + 128 * j < n ∧
      ∃ t₂ m₂ t₃ m₃ w₀ w' t₁ m₁ f₁, Steps (cs k) (Grid.thread g k) m t₂ m₂ ∧
        step (cs k) t₂ m₂ = .ok (.next t₃ m₃) ∧ w = w₀ ++ u :: v :: w' ∧
        FrameSteps (cs k) t₃ m₃ (w₀ ++ [u, v]) t₁ m₁ ∧ t₁.frames = [f₁] ∧ f₁.label = v ∧
        f₁.pc = phiCount vadd1024.fn_0 v ∧ FrameSteps (cs k) t₁ m₁ (v :: w') t' m' := by
  obtain ⟨hlt, t₂, m₂, f₂, t₃, m₃, w₀, w', t₁, m₁, f₁, hS, -, -, -, -, -, r⟩ :=
    guard_grid_stmt hs hL hg hn hn31 hk hj h hu hT hne hp hv
  exact ⟨hlt, t₂, m₂, t₃, m₃, w₀, w', t₁, m₁, f₁, hS, r⟩

open MojoProof.Sem in
-- `vadd1024_guard_grid`'s launch premises at the launch of `⌈n / 1024⌉` blocks of 128 threads
-- along `x` (`launch2`), for every `n` from 1 to below `2^31`: valid, with at most `2^21` blocks
example {n : Nat} (h0 : 0 < n) (hn : n < 2 ^ 31) :
    (launch2 ((n + 1023) / 1024) 1 128 1).Valid ∧
      (launch2 ((n + 1023) / 1024) 1 128 1).grid .x ≤ 2 ^ 21 :=
  ⟨launch2_valid ⟨by omega, by decide, by decide, by decide, by omega, by decide, by decide⟩,
    show (n + 1023) / 1024 ≤ 2 ^ 21 by omega⟩

open MojoProof.Sem in
-- past the bound: `%8 = shl i32 %7, 10` at `ctaid.x = 2^21` is the word of `2^31`, which
-- `icmp slt` orders below the word of 1, so at `n = 1` block `2^21`'s thread 0 passes `%20` at the
-- offset `2^31`, a negative word
example : intBin 32 .shl {} (.bits 32 (BitVec.ofNat 32 (2 ^ 21))) (.bits 32 (BitVec.ofNat 32 10)) =
    .ok (.bits 32 (BitVec.ofNat 32 (2 ^ 31))) := rfl
example : ICmp.slt.holds (BitVec.ofNat 32 (2 ^ 31)) (BitVec.ofNat 32 1) = true := by decide

open MojoProof.Sem in
-- at `ctaid.x = 2^22` it is the word 0, block 0's, and the word of `2^22 * 2^10 + o` is that of
-- `o`: threads of blocks 0 and `2^22` with one `tid.x` have equal offset words (these two
-- examples, no run), so their stores, each predicated on its guard, write one cell if both run:
-- a potential collision
example : intBin 32 .shl {} (.bits 32 (BitVec.ofNat 32 (2 ^ 22))) (.bits 32 (BitVec.ofNat 32 10)) =
    .ok (.bits 32 (BitVec.ofNat 32 0)) := rfl
example (o : Nat) : BitVec.ofNat 32 (2 ^ 22 * 2 ^ 10 + o) = BitVec.ofNat 32 o := by
  apply BitVec.eq_of_toNat_eq
  simp only [BitVec.toNat_ofNat]
  omega

-- statements 13 to 20 of vadd_b1024.ll's entry block, its conditions `%20` to `%27`, are `icmp`s
#guard (vadd1024.fn_0.blocks[0]?.map fun b => (b.stmts.toList.drop 13).take 8 |>.all fun st =>
  match st.inst with | .icmp .. => true | _ => false) == some true

-- its 24 conditional branches on a register: each has two destinations, the first (the side
-- taken when bit 0 is 1) with the branch's block as its one predecessor
#guard (vadd1024.fn_0.blocks.toList.filterMap fun b => match b.term with
    | .condBr (.loc _) d e => some (b.label, d, e)
    | _ => none) |> fun l => l.length == 24 && l.all fun (u, d, e) => d != e &&
  vadd1024.fn_0.blocks.toList.all fun b => !(vadd1024.fn_0.succs b.label).contains d || b.label == u

-- `vadd1024_guard_at`'s `hu`, `hT`, `hne` and `hp` hold at three blocks for each guard `j < 8`
-- (24 in all; at `j = 0`, `vadd1024_guard_launch`'s): the three branches on `%(20 + j)` (each is
-- tested three times), each the first block of its label, to two labels, the first with that
-- block as its one predecessor
#guard (List.range 8).all fun j => (vadd1024.fn_0.blocks.toList.filterMap fun b =>
    match b.term with
    | .condBr (.loc r) d e => if r == 20 + j then some (b.label, d, e) else none
    | _ => none) |> fun l => l.length == 3 && l.all fun (u, d, e) => d != e &&
  ((vadd1024.fn_0.blocks.find? (·.label == u)).any fun b => match b.term with
    | .condBr (.loc r) d' e' => r == 20 + j && d' == d && e' == e
    | _ => false) &&
  vadd1024.fn_0.blocks.toList.all fun b => !(vadd1024.fn_0.succs b.label).contains d || b.label == u

-- what `MojoProof.Sym.Block.sound_ptrs`' `hds` asks at each of the 24, from their summaries at
-- their `phiCount` (`summarizeAt`): at the first 16, whose one statement is a `load i32, ptr
-- addrspace(1)`, the load node's value (twice: the statement's and its edge's into the join's
-- `phi`) and the load's run, without a fault; at the last 8, a `store`, the store's run
#guard (vadd1024.fn_0.blocks.toList.filterMap fun b => match b.term with
    | .condBr (.loc _) d _ => some d
    | _ => none).map (fun d => (MojoProof.Sym.summarizeAt false vadd1024.prog vadd1024.fn_0 d
      (MojoProof.Sym.phiCount vadd1024.fn_0 d) fun σ tm => σ.exitAt vadd1024.fn_0 d tm).map
      fun S => S.obls.map fun
        | .mem [.load ..] => "load" | .mem [.store ..] => "store" | .ok (.node _) => "ok node"
        | _ => "other") ==
  List.replicate 16 (some ["ok node", "load", "ok node"]) ++ List.replicate 8 (some ["store"])

/-! Failures. -/

/-- The first function of the module parsed from `text`, before the expansion and the check. -/
def fnOf (text : String) : Option Func :=
  (parse text.toUTF8).toOption.bind (·.funcs[0]?)

open MojoProof.Sem MojoProof.Sym in
/-- A `sext` from `i32` to `i64` with result `xr` whose operand evaluates to the word of `o`,
`2 o < 2^32`, continues with a frame holding the 64-bit word of `o` at `xr` (`exec_cast`,
`intCast_sext_ofNat`). -/
private theorem sext_set {c : Ctx} {s : Scope} {k : Nat} {g g' : Frame} {m'' : Mem} {st : Stmt}
    {a : Value} {xr o : Nat} (he : exec c s k g st = .ok (.next g' m''))
    (hmd : st.checkMd = .ok ()) (hi : st.inst = .cast .sext (.mk (.int 32) a) (.int 64))
    (hx : st.res = some xr) (ha : evalV s (.int 32) a = .ok (.bits 32 (BitVec.ofNat 32 o)))
    (ho : 2 * o < 2 ^ 32) : g'.regs xr = some (.bits 64 (BitVec.ofNat 64 o)) := by
  obtain rfl := exec_det he (exec_cast hmd hi ha (intCast_sext_ofNat 64 ho))
  simp [Frame.set, hx]

open MojoProof.Sem MojoProof.Sym in
/-- **To the index word of guard `j` of vadd_b1024.ll's entry block**, for every `j < 8`, with
`off_walk`'s premises: the steps from `t` reach a frame `G` of the block at statement `22 + 2 j`,
from which the run goes on, holding at `%(28 + 2 j)` the 64-bit word of the offset
`ctaid.x * 2^10 + tid.x % 128 + 128 j` (statement `21 + 2 j`, `sext` of `off_walk`'s 32-bit
word, below `2^31`), and at `%0` `f`'s value. One kernel's proof: the statements' positions and
registers are vadd_b1024.ll's. -/
private theorem idx_walk {c : Ctx} {L : Launch} {k : Nat} {t t' : Thread} {m m' : Mem}
    {w : List Nat} {f : Frame} {rest : List Frame} {j : Nat}
    (hL : L.Valid) (hc : c.env = L.env k) (hP : c.prog = vadd1024.prog)
    (hcta : (L.env k).sreg .ctaid .x < 2 ^ 21) (hj : j < 8)
    (h : FrameSteps c t m w t' m') (hf : t.frames = f :: rest) (hfn : f.fn = vadd1024.fn_0)
    (hl : f.label = 6) (hp0 : f.pc = 0) (hw : w.tail ≠ []) :
    ∃ tG mG G, Steps c t m tG mG ∧ tG.frames = G :: rest ∧ G.fn = vadd1024.fn_0 ∧
      G.label = 6 ∧ G.pc = 22 + 2 * j ∧ FrameSteps c tG mG w t' m' ∧
      G.regs (28 + 2 * j) = some (.bits 64 (BitVec.ofNat 64
        ((L.env k).sreg .ctaid .x * 2 ^ 10 + (L.env k).sreg .tid .x % 128 + 128 * j))) ∧
      G.regs 0 = f.regs 0 := by
  obtain ⟨tG, mG, G, hSG, hG, hfnG, hlG, hpG, hRG, rG, -, k0G⟩ :=
    off_walk hL hc hP hcta hj h hf hfn hl hp0 hw
  generalize ho : (L.env k).sreg .ctaid .x * 2 ^ 10 + (L.env k).sreg .tid .x % 128 + 128 * j = o
    at rG ⊢
  have htid := (Launch.sreg_lt hL k .x).1
  have ho31 : 2 * o < 2 ^ 32 := by omega
  have hbG : G.fn.blocks.find? (·.label == G.label) = some entryB := by rw [hfnG, hlG]; rfl
  have hsz : 37 ≤ entryB.stmts.size := by decide +kernel
  have hres : ∀ i (hi : i < entryB.stmts.size), i < 37 → entryB.stmts[i].res = some (i + 7) := by
    decide +kernel
  have hne : ∀ i (hi : i < entryB.stmts.size) r, i < 37 → i + 7 ≠ r →
      entryB.stmts[i].res ≠ some r := fun i hi r h1 h2 e =>
    h2 (Option.some.inj ((hres i hi h1).symm.trans e))
  -- statement `21 + 2 j`, `%(28 + 2 j) = sext i32 %(11 + j) to i64` (`%19` at `j = 7`)
  obtain ⟨t₁, m₁, g₁, t₂, m₂, g₂, hS₁, -, -, -, -, hs₁, h₂, hfn₂, hl₂, hp₂, ⟨_, he₁⟩, hR₂,
    hK₁⟩ := hRG.exec_at hG hbG hw (i := 21 + 2 * j) (by split at hpG <;> omega) (by omega)
  have hst₁ : (entryB.stmts[21 + 2 * j]'(by omega)).inst =
        .cast .sext (.mk (.int 32) (.loc (if j < 7 then 11 + j else 19))) (.int 64) ∧
      (entryB.stmts[21 + 2 * j]'(by omega)).res = some (28 + 2 * j) ∧
      (entryB.stmts[21 + 2 * j]'(by omega)).checkMd = .ok () := by
    interval_cases j <;> exact ⟨rfl, rfl, rfl⟩
  have r28 := sext_set he₁ hst₁.2.2 hst₁.1 hst₁.2.1
    (evalV_loc ((hK₁ _ fun i hi h1 h2 => hne i hi _ (by omega) (by split at hpG <;> split <;>
      omega)).trans rG)) ho31
  have k0₂ : g₂.regs 0 = G.regs 0 :=
    (exec_regs he₁ (r := 0) fun e => absurd (Option.some.inj (hst₁.2.1.symm.trans e))
      (by omega)).trans (hK₁ 0 fun i hi h1 h2 => hne i hi 0 (by omega) (by omega))
  exact ⟨t₂, m₂, g₂, hSG.trans (hS₁.trans_step hs₁ (.refl _ _)), h₂, hfn₂.trans hfnG,
    hl₂.trans hlG, by omega, hR₂, r28, k0₂.trans k0G⟩

open MojoProof.Sem MojoProof.Sym in
/-- **vadd_b1024.ll's index words at a run's end**: for every guard `j < 8`, valid launch `L`,
thread number `k`, context `c` at the environment `L.env k` running vadd_b1024.ll's program, with
block index `ctaid.x` below `2^21`, and every run `FrameSteps c t m w t' m'` of one frame from
frames `f :: rest`, whose top frame is at the kernel's entry (block 6, position 0), to frames
`f' :: rest'` that leaves the entry block: `f'` holds at `%(28 + 2 j)` the 64-bit word of the
offset `ctaid.x * 2^10 + tid.x % 128 + 128 j` at `L.env k` (statement `21 + 2 j` of the entry
block, `idx_walk`; no later block defines it, `FrameSteps.regs_def`), the index of the
`getelementptr`s into `x`, `y` and the output at guard `j`. One kernel's proof: the positions and
registers are vadd_b1024.ll's. -/
theorem vadd1024_idx {c : Ctx} {L : Launch} {k : Nat} {t t' : Thread} {m m' : Mem}
    {w : List Nat} {f f' : Frame} {rest rest' : List Frame} {j : Nat}
    (hL : L.Valid) (hc : c.env = L.env k) (hP : c.prog = vadd1024.prog)
    (hcta : (L.env k).sreg .ctaid .x < 2 ^ 21) (hj : j < 8)
    (h : FrameSteps c t m w t' m') (hf : t.frames = f :: rest) (ht' : t'.frames = f' :: rest')
    (hfn : f.fn = vadd1024.fn_0) (hl : f.label = 6) (hp0 : f.pc = 0) (hw : w.tail ≠ []) :
    f'.regs (28 + 2 * j) = some (.bits 64 (BitVec.ofNat 64
      ((L.env k).sreg .ctaid .x * 2 ^ 10 + (L.env k).sreg .tid .x % 128 + 128 * j))) := by
  obtain ⟨t₂, m₂, g₂, -, h₂, hfn₂, hl₂, hp₂, hR₂, r28, -⟩ :=
    idx_walk hL hc hP hcta hj h hf hfn hl hp0 hw
  have hb₂ : g₂.fn.blocks.find? (·.label == g₂.label) = some entryB := by rw [hfn₂, hl₂]; rfl
  have hsz : 37 ≤ entryB.stmts.size := by decide +kernel
  have hres : (entryB.stmts[21 + 2 * j]'(by omega)).res = some (28 + 2 * j) := by
    interval_cases j <;> rfl
  exact (hR₂.regs_def (rk := vadd1024.fn_0.pos) (i := 21 + 2 * j) h₂ ht'
    (by rw [hfn₂]; exact vadd1024_forward) (by rw [hfn₂]; exact vadd1024_ssa) hb₂ (by omega)
    (by omega) hres).trans r28

open MojoProof.Sem MojoProof.Sym in
/-- **vadd_b1024.ll's pointers to `x`'s elements at a run's end**: for every guard `j < 8`,
valid launch `L`, thread number `k`, context `c` at the environment `L.env k` running
vadd_b1024.ll's program, with block index `ctaid.x` below `2^21`, every run
`FrameSteps c t m w t' m'` of one frame from frames `f :: rest`, whose top frame is at the
kernel's entry (block 6, position 0), to frames `f' :: rest'` that leaves the entry block, whose
entry frame holds at `%0` the pointer to byte 0 of block `cb`, a buffer of `m` (`Mem.Buffer`, of
`size` bytes, any alignment and access) whose address plus `size` is at most `2 ^ 64`, the
pointer width of address space 1, and with the offset `o = ctaid.x * 2^10 + tid.x % 128 + 128 j`
at `L.env k` having `4 o + 4 ≤ size`: `f'` holds at `%(29 + 2 j)` the pointer to byte `4 o` of
`cb`. The entry block sets it (statement `21 + 2 j`, `sext` of the offset's word, `idx_walk`;
statement `22 + 2 j`, `getelementptr [4 x i8]` of `%0` by it, `gep_buffer` at `m`, whose blocks'
shapes the steps keep, `Steps.keeps`, `gep_shape`) and no later block defines it
(`FrameSteps.regs_def`). It asks no guard: the pointer is set before the branches. The
`getelementptr` registers of `y` and of the output are set in later blocks
(`MojoProofTest.DagAccess.vadd1024_ptr`). One kernel's proof: the positions and registers are
vadd_b1024.ll's. -/
theorem vadd1024_xptr {c : Ctx} {L : Launch} {k : Nat} {t t' : Thread} {m m' : Mem}
    {w : List Nat} {f f' : Frame} {rest rest' : List Frame} {j cb size al : Nat} {wr : Bool}
    (hL : L.Valid) (hc : c.env = L.env k) (hP : c.prog = vadd1024.prog)
    (hcta : (L.env k).sreg .ctaid .x < 2 ^ 21) (hj : j < 8)
    (h : FrameSteps c t m w t' m') (hf : t.frames = f :: rest) (ht' : t'.frames = f' :: rest')
    (hfn : f.fn = vadd1024.fn_0) (hl : f.label = 6) (hp0 : f.pc = 0) (hw : w.tail ≠ [])
    (h0 : f.regs 0 = some (.ptr ⟨cb, 0⟩)) (hB : m.Buffer cb size al wr)
    (hF : ∃ blk, m.blocks cb = some blk ∧ blk.addr + size ≤ 2 ^ 64)
    (hin : 4 * ((L.env k).sreg .ctaid .x * 2 ^ 10 + (L.env k).sreg .tid .x % 128 + 128 * j) + 4 ≤
      size) :
    f'.regs (29 + 2 * j) = some (.ptr ⟨cb, ((((L.env k).sreg .ctaid .x * 2 ^ 10 +
      (L.env k).sreg .tid .x % 128 + 128 * j) * 4 : Nat) : Int)⟩) := by
  obtain ⟨t₂, m₂, g₂, hS₂, h₂, hfn₂, hl₂, hp₂, hR₂, r28, k0₂⟩ :=
    idx_walk hL hc hP hcta hj h hf hfn hl hp0 hw
  generalize ho : (L.env k).sreg .ctaid .x * 2 ^ 10 + (L.env k).sreg .tid .x % 128 + 128 * j = o
    at r28 hin ⊢
  have hsz : 37 ≤ entryB.stmts.size := by decide +kernel
  -- statement `22 + 2 j`, `%(29 + 2 j) = getelementptr [4 x i8], ptr addrspace(1) %0,
  -- i64 %(28 + 2 j)`
  have hb₂ : g₂.fn.blocks.find? (·.label == g₂.label) = some entryB := by rw [hfn₂, hl₂]; rfl
  obtain ⟨t₃, m₃, g₃, t₄, m₄, g₄, hS₃, h₃, -, -, -, hs₃, h₄, hfn₄, hl₄, hp₄, ⟨_, he₃⟩, hR₄,
    hK₃⟩ := hR₂.exec_at h₂ hb₂ hw (i := 22 + 2 * j) (by omega) (by omega)
  have hst₃ : (entryB.stmts[22 + 2 * j]'(by omega)).inst =
        .gep {} (.arr 4 (.int 8)) (.mk (.ptr 1) (.loc 0)) [.mk (.int 64) (.loc (28 + 2 * j))] ∧
      (entryB.stmts[22 + 2 * j]'(by omega)).res = some (29 + 2 * j) ∧
      (entryB.stmts[22 + 2 * j]'(by omega)).checkMd = .ok () := by
    interval_cases j <;> exact ⟨rfl, rfl, rfl⟩
  have r28₃ : g₃.regs (28 + 2 * j) = _ := (hK₃ _ fun i _ h1 h2 => by omega).trans r28
  have r0₃ : g₃.regs 0 = some (.ptr ⟨cb, 0⟩) :=
    ((hK₃ 0 fun i _ h1 h2 => by omega).trans k0₂).trans h0
  -- the steps keep block `cb`'s shape, so the `getelementptr` at `m₃` is the one at `m`
  have hkeep := (hS₂.trans hS₃).keeps
  obtain ⟨blk, hblk, -⟩ := id hB
  have hshape : m.SameShape (· = cb) m₃ := hkeep.sameShape fun b hb hn => by
    subst hb; rw [hblk] at hn; cases hn
  have hlay : vadd1024.prog.layout.size (.arr 4 (.int 8)) = 4 ∧
      (vadd1024.prog.layout.ptr 1).1 = 64 := by decide +kernel
  have hg := gep_buffer (l := vadd1024.prog.layout) (M := m) (fl := {}) (src := .arr 4 (.int 8))
    (a := 1) (w := 64) (K := o) rfl (Mem.Buffer.bufferIn hB) (Or.inr rfl)
    (by obtain ⟨b', hb', hb'f⟩ := hF; exact ⟨b', hb', by rw [ite_eq_left rfl, hlay.2]; exact hb'f⟩)
    (by rw [hlay.2]) (by omega) (by rw [hlay.1, hlay.2]; omega) (by rw [hlay.1]; omega)
  rw [gep_shape hshape (x := .ptr ⟨cb, 0⟩) rfl, hlay.1] at hg
  have he' := exec_gep (c := c) (s := c.scope m₃ g₃ t₃.k) (k := t₃.k) (f := g₃) hst₃.2.2 hst₃.1
    (is := [.bits 64 (BitVec.ofNat 64 o)])
    (by simp only [evalTVs, evalTV, evalV_loc (s := c.scope m₃ g₃ t₃.k) r28₃, bind,
      Except.bind, pure, Except.pure])
    (evalV_loc r0₃) (by rw [hP]; exact hg)
  have r29 : g₄.regs (29 + 2 * j) = some (.ptr ⟨cb, ((o * 4 : Nat) : Int)⟩) := by
    rw [exec_det he₃ he']; simp [Frame.set, hst₃.2.1]
  -- no later block defines it
  refine (hR₄.regs_def (rk := vadd1024.fn_0.pos) (i := 22 + 2 * j) h₄ ht'
    (by rw [hfn₄, hfn₂]; exact vadd1024_forward)
    (by rw [hfn₄, hfn₂]; exact vadd1024_ssa)
    (by rw [hfn₄, hl₄]; exact hb₂) (by omega) (by rw [hp₄]; omega) hst₃.2.1).trans r29

open MojoProof.Sem MojoProof.Sym in
/-- **vadd_b1024.ll's guards `%20` to `%27` hold 1-bit words to a run's end**: for every guard
`j < 8`, valid launch `L`, thread number `k`, context `c` at the environment `L.env k` running
vadd_b1024.ll's program, with block index `ctaid.x` below `2^21`, and every run
`FrameSteps c t m w t' m'` of one frame from frames `f :: rest` whose top frame is at the
kernel's entry (block 6, position 0) with a 32-bit word at `%3` (the launch's argument,
`vadd1024_start`), that takes a block after its first and ends at frames `f' :: rest'`: `f'`
holds at `%(20 + j)` a 1-bit word (the `icmp slt`, statement `13 + j`, of the offset's word and
`%3`'s, `exec_icmp_res`, kept by `FrameSteps.regs_def`), so `Cond.bool` of `%(20 + j)` holds at
`f'`'s entry valuation: the obligation the block checker adds for a `br i1 %(20 + j)` in a block
the run enters after the entry. One kernel's guard proof: the positions and registers are
vadd_b1024.ll's. -/
theorem vadd1024_cond_bool {c : Ctx} {L : Launch} {k : Nat} {t t' : Thread} {m m' : Mem}
    {w : List Nat} {f f' : Frame} {rest rest' : List Frame} {j : Nat} {b : BitVec 32}
    (hL : L.Valid) (hc : c.env = L.env k) (hP : c.prog = vadd1024.prog)
    (hcta : (L.env k).sreg .ctaid .x < 2 ^ 21) (hj : j < 8)
    (h : FrameSteps c t m w t' m') (hf : t.frames = f :: rest) (ht' : t'.frames = f' :: rest')
    (hfn : f.fn = vadd1024.fn_0) (hl : f.label = 6) (hp0 : f.pc = 0) (hw : w.tail ≠ [])
    (h3 : f.regs 3 = some (.bits 32 b)) :
    (∃ x : BitVec 1, f'.regs (20 + j) = some (.bits 1 x)) ∧
      ∀ vs, (Cond.bool (.reg (20 + j))).Holds (Valuation.entry c t'.k m' f') vs := by
  obtain ⟨tG, mG, G, -, hG, hfnG, hlG, hpG, hRG, rG, k3G, -⟩ :=
    off_walk hL hc hP hcta hj h hf hfn hl hp0 hw
  have hbG : G.fn.blocks.find? (·.label == G.label) = some entryB := by rw [hfnG, hlG]; rfl
  have hsz : 13 + j < entryB.stmts.size := by
    have : 21 ≤ entryB.stmts.size := by decide +kernel
    omega
  have hres : (entryB.stmts[13 + j]'hsz).res = some (20 + j) := by interval_cases j <;> rfl
  have hI : (entryB.stmts[13 + j]'hsz).inst =
      .icmp .slt (.int 32) (.loc (if j < 7 then 11 + j else 19)) (.loc 3) := by
    interval_cases j <;> rfl
  obtain ⟨t₂, m₂, f₂, t₃, m₃, f₃, -, -, -, -, -, -, h₃, hfn₃, hl₃, hp₃, ⟨_, he⟩, hR₃, hK⟩ :=
    hRG.exec_at hG hbG hw (i := 13 + j) (by rw [hpG]; split <;> omega) hsz
  have hn : ∀ j < 8, ∀ i (hi : i < entryB.stmts.size), (if j < 7 then 5 + j else 13) ≤ i →
      i < 13 + j → entryB.stmts[i].res ≠ some (if j < 7 then 11 + j else 19) ∧
        entryB.stmts[i].res ≠ some 3 := by decide +kernel
  have r' := (hK _ fun i hi h1 h2 => (hn j hj i hi (by rw [← hpG]; exact h1) h2).1).trans rG
  have k3 := ((hK 3 fun i hi h1 h2 =>
    (hn j hj i hi (by rw [← hpG]; exact h1) h2).2).trans k3G).trans h3
  obtain ⟨va, vb, r, ha, hb, hr, hx⟩ := exec_icmp_res he hI hres
  obtain rfl := Except.ok.inj ((evalV_loc (t := .int 32) r').symm.trans ha)
  obtain rfl := Except.ok.inj ((evalV_loc (t := .int 32) k3).symm.trans hb)
  rw [MojoProof.Sym.icmp_bits] at hr
  obtain rfl := Except.ok.inj hr
  have hb₃ : f₃.fn.blocks.find? (·.label == f₃.label) = some entryB := by
    rw [hfn₃, hl₃]; exact hbG
  have r20 := (hR₃.regs_def (rk := vadd1024.fn_0.pos) (i := 13 + j) h₃ ht'
    (by rw [hfn₃, hfnG]; exact vadd1024_forward) (by rw [hfn₃, hfnG]; exact vadd1024_ssa)
    hb₃ hsz (by rw [hp₃]; omega) hres).trans hx
  obtain ⟨x, hx1⟩ : ∃ x : BitVec 1, f'.regs (20 + j) = some (.bits 1 x) := ⟨_, r20⟩
  exact ⟨⟨x, hx1⟩, fun vs => ⟨1, x, by simp only [SVal.eval, Valuation.entry, hx1, pure,
    Except.pure]⟩⟩

open MojoProof.Sym in
-- the 23 blocks after the entry that end in a `br i1` branch on one of `%20` to `%27`, and the
-- block checker's summary of each from its `phiCount` carries `Cond.bool` of that register,
-- which `vadd1024_cond_bool` discharges
#guard (vadd1024.fn_0.blocks.toList.filterMap fun b => match b.term with
  | .condBr (.loc r) _ _ => if b.label == 6 then none else some (decide (20 ≤ r ∧ r < 28) &&
      ((summarizeAt false vadd1024.prog vadd1024.fn_0 b.label (phiCount vadd1024.fn_0 b.label)
        (fun σ tm => σ.exitAt vadd1024.fn_0 b.label tm)).any fun S =>
          S.obls.contains (.bool (.reg r))))
  | _ => none) == List.replicate 23 true

open MojoProof.Sem MojoProof.Sym in
/-- **The entry's `br i1 %20` is on a 1-bit word at every valid launch**: the block checker's
summary `S` of vadd_b1024.ll's entry block 6 (`summarizeAt` from position 0) carries `Cond.bool` of
its node 13, the `icmp slt` of `%11` (node 4) and `%3`, and node 13 is a 1-bit word, so the
`Cond.bool` holds, at every valuation of the kernel's program and function at an environment
`L.env k` of a valid launch with a 32-bit word at `%3`. Node 4 is the `or disjoint` of `shl ctaid.x, 10` (node 1) and `tid.x & 127` (node 3): the
declarations' `range`s keep both registers' words (`SNode.eval_sreg`, `Launch.sreg_bound`), the
`shl` is the shift (`intBin_shl_lt`), with no set bit below 10, and `tid.x & 127` none from 7
(`shiftLeft_and_lt`), so the `or` is their `|||`, not poison (`intBin_or_of_and`), and the `icmp`
a 1-bit word. No bound on `ctaid.x` but the launch's: the `shl` wraps modulo
`2 ^ 32`, which changes the offset (`vadd1024_guard_grid` asks at most `2 ^ 21` blocks) but not the
`or`'s disjointness. A per-block reader other than `vadd1024_cond_bool`'s, which reads a register
set before the block: the condition here is a node of the block's own table. One kernel's entry
block. -/
theorem vadd1024_entry_bool : ∃ S, summarizeAt false vadd1024.prog vadd1024.fn_0 6 0
      (fun σ tm => σ.exitAt vadd1024.fn_0 6 tm) = some S ∧ Cond.bool (.node 13) ∈ S.obls ∧
    ∀ {V : Valuation} {L : Launch} {k : Nat} {b : BitVec 32}, L.Valid → V.ctx.env = L.env k →
      V.ctx.prog = vadd1024.prog → V.fn = vadd1024.fn_0 → V.regs 3 = some (.bits 32 b) →
      (∃ x : BitVec 1, (SVal.node 13).eval V (vals V S.nodes) = .ok (.bits 1 x)) ∧
        (Cond.bool (.node 13)).Holds V (vals V S.nodes) := by
  have h : (match summarizeAt false vadd1024.prog vadd1024.fn_0 6 0
      (fun σ tm => σ.exitAt vadd1024.fn_0 6 tm) with
    | some S => S.obls.contains (.bool (.node 13)) && S.nodes.take 5 == [.call 6 0,
        .bin .shl {} 32 (.node 0) (.int 32 10), .call 6 2, .bin .and {} 32 (.node 2) (.int 32 127),
        .bin .or { disjoint := true } 32 (.node 1) (.node 3)] &&
        S.nodes[13]? == some (.icmp .slt 32 (.node 4) (.reg 3))
    | none => false) = true := by decide +kernel
  split at h
  case h_2 => cases h
  rename_i S hS
  simp only [Bool.and_eq_true, List.contains_iff_mem, beq_iff_eq] at h
  obtain ⟨⟨hb, h5⟩, h13⟩ := h
  refine ⟨S, hS, hb, fun {V L k b} hL hc hP hF h3 => ?_⟩
  have hn : ∀ i < 5, S.nodes[i]? = (S.nodes.take 5)[i]? := fun i hi =>
    (List.getElem?_take_of_lt hi).symm
  rw [h5] at hn
  have hst : ∀ pc, V.stmt 6 pc = entryB.stmts[pc]? := fun pc => by
    rw [Valuation.stmt, hF]
    rfl
  -- nodes 0 to 4: `ctaid.x`, its `shl` by 10, `tid.x`, its `and` with 127, their `or disjoint`
  have v0 := vals_getElem?_eval (hn 0 (by decide)) (SNode.eval_sreg _ hP (hst 0) rfl rfl rfl
    (by decide +kernel) (by decide) (by rw [hc]; exact Launch.sreg_bound hL k _ _))
  have hshl : ∀ x : BitVec 32, intBin 32 .shl {} (.bits 32 x) (.bits 32 (BitVec.ofInt 32 10)) =
      .ok (.bits 32 (x <<< 10)) := fun x =>
    intBin_shl_lt (k := 10) rfl rfl x (by decide) (by decide)
  have v1 := vals_getElem?_eval (hn 1 (by decide)) (SNode.eval_bin_of
    (SVal.eval_node_take (by decide) v0) rfl (hshl _))
  have v2 := vals_getElem?_eval (hn 2 (by decide)) (SNode.eval_sreg _ hP (hst 2) rfl rfl rfl
    (by decide +kernel) (by decide) (by rw [hc]; exact Launch.sreg_bound hL k _ _))
  have hand : ∀ x : BitVec 32, intBin 32 .and {} (.bits 32 x) (.bits 32 (BitVec.ofInt 32 127)) =
      .ok (.bits 32 (x &&& BitVec.ofInt 32 127)) := fun x => by
    simp only [intBin, and_self, dite_true, BitVec.cast_eq, intBits, Bool.false_eq_true,
      ↓reduceIte]
    rfl
  have v3 := vals_getElem?_eval (hn 3 (by decide)) (SNode.eval_bin_of
    (SVal.eval_node_take (by decide) v2) rfl (hand _))
  have hlow : ∀ x : BitVec 32, (x &&& BitVec.ofInt 32 127).toNat < 2 ^ 10 := fun x => by
    rw [BitVec.toNat_and]
    exact lt_of_le_of_lt Nat.and_le_right (by decide)
  have hor : ∀ x y : BitVec 32, intBin 32 .or { disjoint := true } (.bits 32 (x <<< 10))
      (.bits 32 (y &&& BitVec.ofInt 32 127)) =
        .ok (.bits 32 (x <<< 10 ||| (y &&& BitVec.ofInt 32 127))) := fun x y =>
    intBin_or_of_and _ (shiftLeft_and_lt x (hlow y))
  have v4 := vals_getElem?_eval (hn 4 (by decide)) (SNode.eval_bin_of
    (SVal.eval_node_take (by decide) v1) (SVal.eval_node_take (by decide) v3) (hor _ _))
  -- node 13: the `icmp slt` of node 4 and `%3`
  have v13 := vals_getElem?_eval (V := V) h13 (r := .ok (Val.ofBool _)) (by
    simp only [SNode.eval, SVal.eval_node_take (j := 13) (by decide) v4, SVal.eval_reg h3, bind,
      Except.bind]
    exact MojoProof.Sym.icmp_bits _ _ _ _ _)
  exact ⟨⟨_, SVal.eval_node v13⟩, 1, _, SVal.eval_node v13⟩

/-- A counted loop: the block `loop` branches to itself. -/
def loopText : String :=
  "define void @f(i32 %n) {\nentry:\n  br label %loop\nloop:\n  \
  %i = phi i32 [ 0, %entry ], [ %j, %loop ]\n  %j = add i32 %i, 1\n  \
  %c = icmp slt i32 %j, %n\n  br i1 %c, label %loop, label %exit\nexit:\n  ret void\n}\n"

/-- A function without a cycle whose block `b`, listed last, branches to `a`, listed before it. -/
def unorderedText : String :=
  "define void @f() {\nentry:\n  br label %b\na:\n  ret void\nb:\n  br label %a\n}\n"

/-- The rank of a label of function `fn`: the position of its name in `order`, else the length
of `order`. -/
def rankBy (fn : Func) (order : List String) (l : Nat) : Nat :=
  (order.findIdx? (· == fn.names.getD l "")).getD order.length

#guard (fnOf loopText).map (fun fn => (fn.forward, fn.ssa)) == some (false, true)
#guard (fnOf loopText).map (fun fn => fn.forwardBy (rankBy fn ["entry", "loop", "exit"])) ==
  some false
#guard (fnOf unorderedText).map Func.forward == some false
#guard (fnOf unorderedText).map (fun fn => fn.forwardBy (rankBy fn ["entry", "b", "a"])) ==
  some true

/-- Function `fn` with the result of statement `i` of its first block set to `r`. -/
def resultAt (fn : Func) (i r : Nat) : Func :=
  { fn with blocks := fn.blocks.modify 0 fun b =>
    { b with stmts := b.stmts.modify i fun st => { st with res := some r } } }

-- vadd_b128.ll's kernel with its second statement's result that of its first, then with its
-- first statement's result its first parameter.
#guard (vadd128.fn_0.blocks[0]?.bind (·.stmts[0]?)).bind (·.res) |>.any fun r =>
  !(resultAt vadd128.fn_0 1 r).ssa
#guard (vadd128.fn_0.params.head?.bind (·.name)).any fun r => !(resultAt vadd128.fn_0 0 r).ssa
#guard ((vadd128.fn_0.blocks[0]?.map (·.stmts.size)).getD 0) ≥ 2

end MojoProofTest.Dag
