import MojoProof.Sym.Dag
import MojoProof.Sym.DagRun
import MojoProof.Kernels.FootLoopEval
import MojoProofTest.Triton

/-!
# Tests of the block graph's checks (MojoProof/Sym/Dag.lean)

At Triton's vector adds of tests/triton, after the expansion of their predicated loads and stores
(`vadd128`, `vadd1024` and `vadd1024v4` of MojoProofTest/Triton.lean: blocks of 128, of 1024, and
of 1024 with 16-byte accesses): the counts docs/proofs/dag.md gives (blocks, edges, the paths from
the entry block to a `ret` and the blocks on them, with and without a `br i1` on a register the
path already branched on going the way it went), and the order check `Func.forward` and the
single-definition check `Func.ssa`, which they pass; at vadd_b1024.ll, the two checks as theorems
and their consequences for its labels and registers, for the blocks a run of one frame takes and
for the registers it keeps, and the guard of each block of its 24 predicated loads and stores at
the block's entry, with what `Block.sound_ptrs` asks there (MojoProof/Sym/DagRun.lean), the first
guard `%20` as the launch's comparison of the thread's offset against the argument `%3`; the check
of each block and of each edge that makes every run's blocks a path the path checker accepts,
which vadd_b128.ll and vadd_b1024.ll pass and vadd_b1024_d16.ll fails. The order check fails on a
function with a loop and on one without whose blocks are listed out of order, which passes
`Func.forwardBy` at another rank; the single-definition check fails on a function with a result
defined twice and on one with a result that is a parameter.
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
    ∃ w₀ w' t₁ m₁ f₁, w = w₀ ++ u :: v :: w' ∧
      MojoProof.Sym.FrameSteps c t m (w₀ ++ [u, v]) t₁ m₁ ∧ t₁.frames = f₁ :: rest ∧
      f₁.fn = vadd1024.fn_0 ∧ f₁.label = v ∧ f₁.pc = MojoProof.Sym.phiCount vadd1024.fn_0 v ∧
      MojoProof.Sym.FrameSteps c t₁ m₁ (v :: w') t' m' ∧ f₁.regs x = f.regs x ∧
      ∃ (n : Nat) (bv : BitVec n), f.regs x = some (.bits n bv) ∧ bv.getLsbD 0 = true := by
  obtain ⟨w₀, w', t₁, m₁, f₁, hw, hP, h₁, hfn₁, hl₁, hp₁, hR, hk, hx⟩ :=
    h.guard_def hf (by rw [hfn]; exact vadd1024_forward) (by rw [hfn]; exact vadd1024_ssa) hb hi
      hpc hres (by rw [hfn]; exact hu) hT hne (by rw [hfn]; exact hp) hv
  exact ⟨w₀, w', t₁, m₁, f₁, hw, hP, h₁, hfn₁.trans hfn, hl₁, by rw [hp₁, hfn], hR, hk, hx⟩

/-- `vadd1024_guard`'s old statement, without the run to the block's entry. -/
example {c : MojoProof.Sem.Ctx} {t t' : MojoProof.Sem.Thread}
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
    vadd1024_guard h hf hfn hb hi hpc hres hu hT hne hp hv
  exact ⟨w₀, w', t₁, m₁, f₁, hw, h₁, hfn₁, hl₁, hp₁, hR, hk, hx⟩

/-- **vadd_b1024.ll's blocks after a conditional branch are entered with their condition's
comparison, from a frame before it**: for every run `FrameSteps c t m w t' m'` of one frame from
frames `f :: rest` whose top frame runs its kernel, statement `i` of `f`'s block at or after
`f.pc`, `icmp p ty a₁ a₂` with result `x` (at the kernel's entry, `f.pc = 0` at its first block,
each of the conditions `%20` to `%27`, statements 13 to 20, below), and block `v` that the run
takes after its first, whose one predecessor `u` ends in `br i1 %x, label %v, label %e` with `e`
another label: the steps from `t` reach the statement at a frame `f₂` of `f`'s block, holding
`f`'s value at each register that no statement of the block from `f.pc` to before `i` has as its
result, where `a₁` and `a₂` evaluate at the step's scope (`f₂`'s registers) to values whose
`icmpV` is a word `r` with bit 0 set that the statement's step sets at `x`, and then, by a run of
one frame, a thread at `v`'s entry after its `phi`s holding `r` at `x`, from which the run goes on
(`MojoProof.Sym.FrameSteps.guard_exec`, `MojoProof.Sem.exec_icmp_res`). -/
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
  obtain ⟨t₂, m₂, f₂, t₃, m₃, f₃, hS, h₂, -, hl₂, hp₂, hs₂, h₃, ⟨m'', he⟩, hK, w₀, w', t₁, m₁, f₁,
    hw, hP, h₁, hfn₁, hl₁, hp₁, hR, hk, n, bv, hx, hbit⟩ :=
    h.guard_exec (rk := vadd1024.fn_0.pos) hf (by rw [hfn]; exact vadd1024_forward)
      (by rw [hfn]; exact vadd1024_ssa) hb hi hpc hres (by rw [hfn]; exact hu) hT hne
      (by rw [hfn]; exact hp) hv
  obtain ⟨va, vb, r, ha, hb₂, hr, hx'⟩ := MojoProof.Sem.exec_icmp_res he hI hres
  rw [hx'] at hx
  obtain rfl := Option.some.inj hx
  exact ⟨t₂, m₂, f₂, t₃, m₃, f₃, hS, h₂, hl₂, hp₂, hs₂, h₃, hK, va, vb, _, ha, hb₂, hr, hx',
    ⟨n, bv, rfl, hbit⟩, w₀, w', t₁, m₁, f₁, hw, hP, h₁, hfn₁.trans hfn, hl₁, by rw [hp₁, hfn], hR,
    hk.trans hx'⟩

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
/-- **vadd_b1024.ll's first guard `%20` is the launch's comparison of the thread's offset against
the argument `%3`**: for every valid launch `L`, thread number `k`, context `c` at the
environment `L.env k` running vadd_b1024.ll's program, with block index `ctaid.x` below `2^21`
(so `ctaid.x * 2^10` is below `2^31`), and every run `FrameSteps c t m w t' m'` of one frame from
frames `f :: rest` whose top frame is at the kernel's entry (block 6, position 0), and block `v`
that the run takes after its first, whose one predecessor `u` ends in
`br i1 %20, label %v, label %e` with `e` another label: the steps from `t` reach the `icmp`,
statement 13, at a frame `f₂` holding at `%11` the 32-bit word of
`ctaid.x * 2^10 + tid.x % 128` at `L.env k` (statements 0 to 4: the two `call`s, `shl`, `and`,
`or disjoint`) and at `%3` the entry frame's value `vb`; the step sets `%20` to the `icmpV .slt`
of that word and `vb`, a word `r` with bit 0 set, and a run of one frame reaches `v`'s entry
after its `phi`s holding `r` at `%20`, from which the run goes on (`vadd1024_guard_icmp`). One
guard of one kernel: the other seven, `%21` to `%27`, are not stated here. -/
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
  have hw : w.tail ≠ [] := by
    intro h0
    rw [h0] at hv
    cases hv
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
  have k3₇ : g₇.regs 3 = f.regs 3 :=
    (exec_regs he₃ (r := 3) (by decide +kernel)).trans
      ((hK₃ 3 fun j _ _ _ => by omega).trans k3₅)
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
  have k3₉ : g₉.regs 3 = f.regs 3 :=
    (exec_regs he₄ (r := 3) (by decide +kernel)).trans
      ((hK₄ 3 fun j _ _ _ => by omega).trans k3₇)
  -- statements 5 to 12, then the guard `%20 = icmp slt i32 %11, %3`, statement 13
  have hb₉ : g₉.fn.blocks.find? (·.label == g₉.label) = some entryB := by
    rw [hfn₉, hl₉]; exact hb₇
  have hfn₉' : g₉.fn = vadd1024.fn_0 :=
    hfn₉.trans (hfn₇.trans (hfn₅.trans (hfn₃.trans (hfn₁.trans hfn))))
  obtain ⟨t₁₀, m₁₀, f₂, t₁₁, m₁₁, f₃, hS₅, h₁₀, hl₁₀, hp₁₀, hs₁₃, h₁₁, hK₅, va, vb, r, ha, hb',
    hr, hx, hbit, w₀, w', t₁₂, m₁₂, f₁, hw', hP', h₁₂, hfn₁₂, hl₁₂, hp₁₂, hR', hk'⟩ :=
    vadd1024_guard_icmp hR₉ h₉ hfn₉' hb₉ (i := 13) (by decide +kernel) (by omega) rfl rfl hu hT
      hne hp hv
  have hn11 : ∀ j (hj : j < entryB.stmts.size), 5 ≤ j → j < 13 →
      entryB.stmts[j].res ≠ some 11 ∧ entryB.stmts[j].res ≠ some 3 := by decide +kernel
  have r11' : f₂.regs 11 = _ :=
    (hK₅ 11 fun j hj h1 h2 => (hn11 j hj (by omega) h2).1).trans r11
  have k3 : f₂.regs 3 = f.regs 3 :=
    (hK₅ 3 fun j hj h1 h2 => (hn11 j hj (by omega) h2).2).trans k3₉
  obtain rfl := Except.ok.inj ((evalV_loc (t := .int 32) r11').symm.trans ha)
  refine ⟨t₁₀, m₁₀, f₂, t₁₁, m₁₁, f₃,
    hS₀.trans_step hs₀ (hS₁.trans_step hs₁ (hS₂.trans_step hs₂ (hS₃.trans_step hs₃
      (hS₄.trans_step hs₄ hS₅)))), h₁₀,
    hl₁₀.trans (hl₉.trans (hl₇.trans (hl₅.trans (hl₃.trans (hl₁.trans hl))))), hp₁₀, hs₁₃,
    h₁₁, r11', k3, vb, r, k3.symm.trans (MojoProof.Sym.Kernel.evalV_loc_inv hb'), hr, hx, hbit,
    w₀, w', t₁₂, m₁₂, f₁, hw', hP', h₁₂, hfn₁₂, hl₁₂, hp₁₂, hR', hk'⟩

-- statements 13 to 20 of vadd_b1024.ll's entry block, its conditions `%20` to `%27`, are `icmp`s
#guard (vadd1024.fn_0.blocks[0]?.map fun b => (b.stmts.toList.drop 13).take 8 |>.all fun st =>
  match st.inst with | .icmp .. => true | _ => false) == some true

-- its 24 conditional branches on a register: each has two destinations, the first (the side
-- taken when bit 0 is 1) with the branch's block as its one predecessor
#guard (vadd1024.fn_0.blocks.toList.filterMap fun b => match b.term with
    | .condBr (.loc _) d e => some (b.label, d, e)
    | _ => none) |> fun l => l.length == 24 && l.all fun (u, d, e) => d != e &&
  vadd1024.fn_0.blocks.toList.all fun b => !(vadd1024.fn_0.succs b.label).contains d || b.label == u

-- `vadd1024_guard_launch`'s `hu`, `hT`, `hne` and `hp` hold at three blocks: the three branches
-- on `%20` (it is tested three times), each the first block of its label, to two labels, the first
-- with that block as its one predecessor
#guard (vadd1024.fn_0.blocks.toList.filterMap fun b => match b.term with
    | .condBr (.loc 20) d e => some (b.label, d, e)
    | _ => none) |> fun l => l.length == 3 && l.all fun (u, d, e) => d != e &&
  ((vadd1024.fn_0.blocks.find? (·.label == u)).any fun b => match b.term with
    | .condBr (.loc 20) d' e' => d' == d && e' == e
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
