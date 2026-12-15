import MojoProof.Kernels.DagChain
import MojoProofTest.DagWitness
import MojoProof.Kernels.VaddFoot
import MojoProof.Kernels.BitonicFoot
import MojoProofTest.Kernel

/-!
# The edge chains and the tree check, at vadd_b1024.ll and at three small functions

The instances of MojoProof/Kernels/DagChain.lean (which holds for every function):

* `vadd1024_wit_chain`: thread 0's run of `startW` to its `ret` (`runW 0`, 28 labels) is one of
  the chains of vadd_b1024.ll's kernel (`FrameSteps.mem_chains` at `wit_run_ret`). One
  kernel, one launch.
* `vadd1024_wit_bit`: `vadd1024_entry_bool`'s premises at thread 0's entry valuation at
  `startW`, so the entry's `br i1 %20` is on a 1-bit word there, whose `Cond.bool` holds
  (`vadd1024_wit_entry`, the `Cond.bool` only). One kernel, one launch.
* `vadd1024_tree`: the kernel's chains (2^24 of them, never computed), each label `u` with the
  block checker's summary of its block from its `phiCount` and that summary's obligations, pass
  `Kernel.treeOk` (`Kernel.treeOk_summaries`, the summaries by one `decide +kernel` of 49 block
  summaries). One kernel; it names no launch.
* `#guard`s at three functions parsed from text (`Func.chains` evaluated): a diamond's two
  chains, which pass the tree check; a `br i1` with one side ending in `unreachable`, whose one
  chain fails it (the block checker refuses that block, so `Kernel.treeOk_chains`' premise
  fails); a loop, which the order check refuses and whose chains miss the run that goes round
  the loop once (`Func.mem_chains` asks the order check).
* `vadd1024_guard_chains`: `PathGuard` along the kernel's chains at the summaries of
  `vadd1024_tree` (`sumAt`) from thread `k`'s start frame, at every valid launch of at most
  `2^21` blocks with a 32-bit word at argument 3 (`Func.guard_chains`; each `Cond.bool` by
  `vadd1024_entry_bool` and `vadd1024_cond_bool`), given every other obligation at every run's
  block entry. One kernel; every such launch.
* A `#guard`: `Kernel.condDef` reads the entry's compare at both of the entry block's edges at
  fuel 50, the `or disjoint` of `shl ctaid.x, 10` and `tid.x & 127` read by its operands' masks
  (`Kernel.bitsOf`), which share no bit. So `Kernel.footOf_none_of_cond` does not apply at the
  kernel's entry. Another: the index reader takes the entry's `%11` (`Kernel.maskCap`: the mask
  127 is below the stride 1024 and keeps `tid.x` at the launch check's block of 128,
  `Kernel.blockCap`) and refuses `%12` to `%19` (`%12` to `%17` are `or disjoint %11, 128 j`,
  `%18` is `or disjoint` of the unmasked `tid.x` and the shifted `ctaid.x`, `%19` its `or` with
  896); thread 0's chain alone (`labels0`), whose accesses are at `%11`, gets a footprint, and
  thread 0's at a count of 129, which loads `x` at `%12`, gets none. Where the reader stops
  (`accIdx`'s `#guard`): at block 111's load of `x` at `sext %12`, `Kernel.indexKey` and so
  `Kernel.guardCnt` give none, `%12`'s operand `%11` being no `mul` or `shl` of `ctaid.x`
  (`Kernel.isStride32`). `Kernel.footOf` at the 2^24 chains is neither evaluated nor proved
  `none`. Others: the launch test's launch check refuses a block of 256,
  which the index test alone admits and where `%11` is not thread 128's cell; `Kernel.blockCap`
  at `"nvvm.maxntid"="4,32"` is the extents' product, with or without an annotation entry that
  lists no key.
* `ov_foot_none`: at a mutant of the kernel (`ovFn`) whose entry `or disjoint` is of `tid.x` and
  `tid.x & 127`, whose masks share bits 0 to 6, `Kernel.footOf` gives no footprint of its chains
  read on their edges, from one chain's existence (`ovFn_chain`, thread 0's labels) and a
  `decide +kernel` of the entry block's two edges (`ovRefused_eq`: `Kernel.condDef` refuses the
  mutant's compare at every parameter), by `Kernel.footOf_none_of_cond`; the 2^24 chains are not
  read. One kernel.
* `vadd1024_checks`: the checks of `Kernel.safe_of_chains` but the footprint's that
  `vadd1024_tree` and `vadd1024_guard_chains` do not check, by `decide +kernel`. One kernel.
* `vadd_safe_of_chains`: every premise of `Kernel.safe_of_chains` met at vector_addition, at
  `mojo_foot`'s witness launch. One kernel, one launch.
* `#guard`s: the diamond's entry frame with `%c` poison fails its entry summary's `Cond.bool`, so
  `Func.guard_chains`' `hds` does not follow from the checks; block 108 exits into its join by
  `Exit.phi`, which `Kernel.footOf` refuses before a path's last block (`Kernel.footOf_phi`).
* `#guard`s of `Func.doms`: at a function with a block no edge enters (`deadText`) that block
  gets no entry and leaves the join's labels `entry, a`; at the diamond the join's are `entry`;
  at vadd_b1024.ll each of the 49 blocks has one. `Kernel.footBlocks` gives no footprint at
  vadd_b1024.ll (`blocksF_none`) and one at vector_addition (`blocksV_some`).
* The detour (`detourFn`: vector_addition with the block `%20` false enters going on to the store
  block): `Kernel.footOf` refuses its chains (`#guard`), `Kernel.footBlocks` at `Func.doms` gives
  a footprint (`blocksD_eq`) with `vaddF`'s buffers and scalars (`#guard`), whose launch test and
  precondition hold at a launch of 5 threads at count 4 (`detourF_pre`) where the kernel is not
  safe (`detour_unsafe`: thread 4, not below the count, takes the detour, attempts the store past
  the output and faults). So `SafeOfBlocks`,
  `Kernel.safe_of_chains` with that footprint for `hF`, is false (`not_safeOfBlocks`). One
  function, one launch.
-/

namespace MojoProofTest.DagChain

open MojoProof.LLVM MojoProof.Sem MojoProof.Sym MojoProofTest.Triton MojoProofTest.Dag
  MojoProofTest.DagWitness

/-- **Thread 0's run at `startW` is one of vadd_b1024.ll's chains**: the run of one frame from
the start to its `ret` (`runW 0`) has labels `w` in `Func.chains` of the kernel
(`FrameSteps.mem_chains`: the frame at the start is at the first block's label 6,
`vadd1024_start`, and the order check accepts the kernel, `vadd1024_forward`). One launch. -/
theorem vadd1024_wit_chain : ∃ w t' m', runW 0 = some (w, t', m') ∧ w ∈ vadd1024.fn_0.chains := by
  obtain ⟨g, cs, w, t', m', hs, hk, h, -, hw, hR, -⟩ := wit_run_ret
  obtain ⟨f, hf, hfn, hl, -, -⟩ := vadd1024_start hs hk (v := .bits 32 (BitVec.ofNat 32 1)) rfl
  have hb : vadd1024.fn_0.blocks[0]?.map (·.label) = some 6 := by decide +kernel
  refine ⟨w, t', m', hw, ?_⟩
  rw [← hfn]
  exact h.mem_chains hf hR (by rw [hfn]; exact vadd1024_forward) (by rw [hfn, hl]; exact hb)

/-- **`vadd1024_entry_bool` at one launch**: thread 0's frame `f` at `startW`
(`vadd1024_start`) gives the entry valuation (`Valuation.entry`) at the launch's environment
`launchW.env 0` (`Grid.start_ctx`, a valid launch by `launch2_valid`), of the kernel's program
and function, with the word of `n = 1` at `%3`, so node 13, the entry's `br i1 %20`'s condition,
is a 1-bit word there and its `Cond.bool` holds: the `or disjoint` of `shl ctaid.x, 10` and
`tid.x & 127` is no poison. One launch. -/
theorem vadd1024_wit_bit : ∃ g cs f S, startW = .ok (g, cs) ∧ (Grid.thread g 0).frames = [f] ∧
    summarizeAt false vadd1024.prog vadd1024.fn_0 6 0
      (fun σ tm => σ.exitAt vadd1024.fn_0 6 tm) = some S ∧
    (∃ x : BitVec 1, (SVal.node 13).eval (Valuation.entry (cs 0) (Grid.thread g 0).k g.mem f)
      (vals (Valuation.entry (cs 0) (Grid.thread g 0).k g.mem f) S.nodes) = .ok (.bits 1 x)) ∧
    (Cond.bool (.node 13)).Holds (Valuation.entry (cs 0) (Grid.thread g 0).k g.mem f)
      (vals (Valuation.entry (cs 0) (Grid.thread g 0).k g.mem f) S.nodes) := by
  obtain ⟨g, cs, w, t', m', hs, hk, -⟩ := wit_run_ret
  obtain ⟨f, hf, hfn, -, -, h3⟩ := vadd1024_start hs hk (v := .bits 32 (BitVec.ofNat 32 1)) rfl
  obtain ⟨S, hS, -, hb⟩ := vadd1024_entry_bool
  obtain ⟨hP, -, hc, -⟩ := Grid.start_ctx hs 0
  exact ⟨g, cs, f, S, hs, hf, hS, hb (V := Valuation.entry (cs 0) (Grid.thread g 0).k g.mem f)
    (L := launchW) (k := 0) (launch2_valid (by decide)) hc hP hfn h3⟩

/-- **The entry's `Cond.bool` at one launch**: `vadd1024_wit_bit` without the 1-bit word, the
`Cond.bool` of node 13 at thread 0's entry valuation at `startW`. One launch. -/
theorem vadd1024_wit_entry : ∃ g cs f S, startW = .ok (g, cs) ∧ (Grid.thread g 0).frames = [f] ∧
    summarizeAt false vadd1024.prog vadd1024.fn_0 6 0
      (fun σ tm => σ.exitAt vadd1024.fn_0 6 tm) = some S ∧
    (Cond.bool (.node 13)).Holds (Valuation.entry (cs 0) (Grid.thread g 0).k g.mem f)
      (vals (Valuation.entry (cs 0) (Grid.thread g 0).k g.mem f) S.nodes) := by
  obtain ⟨g, cs, f, S, hs, hf, hS, -, h⟩ := vadd1024_wit_bit; exact ⟨g, cs, f, S, hs, hf, hS, h⟩

/-- **vadd_b1024.ll's chains pass the tree check**: each of the kernel's chains (`Func.chains`),
each label `u` with the block checker's summary `S` of its block from its `phiCount`
(`summarizeAt` with `SState.exitAt`) and `S`'s obligations, pass `Kernel.treeOk`, the premise
`ht` of `Kernel.Foot.safe_of_step` (`Kernel.treeOk_summaries`: the order check, and the block
checker summarizes each of the 49 blocks, by `decide +kernel`). The kernel has 2^24 chains: the
check reads none of them. One kernel; no launch. -/
theorem vadd1024_tree : Kernel.treeOk (vadd1024.fn_0.chains.map (List.map fun u =>
    let S := (summarizeAt false vadd1024.prog vadd1024.fn_0 u (phiCount vadd1024.fn_0 u)
      (fun σ tm => σ.exitAt vadd1024.fn_0 u tm)).getD default
    (u, S.obls, S))) = true :=
  Kernel.treeOk_summaries (p := phiCount vadd1024.fn_0) vadd1024_forward (by decide +kernel)
    (by decide +kernel)

/-- A function whose entry branches on `%c` to `a` or `b`, each of which goes to `j`, which
returns. -/
def diamondText : String :=
  "define void @f(i1 %c) {\nentry:\n  br i1 %c, label %a, label %b\na:\n  br label %j\nb:\n  \
  br label %j\nj:\n  ret void\n}\n"

/-- A function whose entry branches on `%c` to `a`, which returns, or to `b`, which ends in
`unreachable`. -/
def unreachText : String :=
  "define void @f(i1 %c) {\nentry:\n  br i1 %c, label %a, label %b\na:\n  ret void\nb:\n  \
  unreachable\n}\n"

/-- The chains of function `fn` (`Func.chains`), each label by its name. -/
def chainNames (fn : Func) : List (List String) :=
  fn.chains.map (·.map (fn.names.getD · ""))

/-- Whether the block checker summarizes each block of function `fn` from its `phiCount` with
`SState.exitAt` (`Kernel.treeOk_summaries`' `hs`), and whether `fn`'s chains with those summaries
pass `Kernel.treeOk` (its conclusion). -/
def treeAt (fn : Func) : Bool × Bool :=
  let S u := (summarizeAt false vadd1024.prog fn u (phiCount fn u)
    (fun σ tm => σ.exitAt fn u tm)).getD default
  (fn.blocks.toList.all fun b => (summarizeAt false vadd1024.prog fn b.label
      (phiCount fn b.label) (fun σ tm => σ.exitAt fn b.label tm)).isSome,
    Kernel.treeOk (fn.chains.map (List.map fun u => (u, (S u).obls, S u))))

-- the diamond: the order check, its two chains, every block summarized, the tree check passes
#guard (fnOf diamondText).map (fun fn => (fn.forward, chainNames fn, treeAt fn)) ==
  some (true, [["entry", "a", "j"], ["entry", "b", "j"]], true, true)
-- `Func.guard_chains`' `hds` does not follow from the function's checks: the diamond's entry
-- frame with `%c` poison (a start passes its arguments to the parameters) fails the entry
-- summary's `Cond.bool`, so every chain's `PathGuard` (its first block's conditions) fails there
#guard (fnOf diamondText).any fun fn => fn.blocks.toList.head?.any fun b =>
  let S := (summarizeAt false vadd1024.prog fn b.label (phiCount fn b.label)
    (fun σ tm => σ.exitAt fn b.label tm)).getD default
  let V : Valuation := ⟨⟨vadd1024.prog, fun _ => none, launchW.env 0, ⟨0, 0⟩, fun _ => 0,
    fun _ => 0⟩, fn, 0, {}, fun _ => some .poison, fun _ => none⟩
  S.obls.any fun d => (d matches .bool _) && !decide (d.Holds V (vals V S.nodes))
-- `unreachable` on one side: one chain, the block checker refuses block `b` (no exit), and the
-- tree check fails, `pathsAt` of `b` being empty
#guard (fnOf unreachText).map (fun fn => (fn.forward, chainNames fn, treeAt fn)) ==
  some (true, [["entry", "a"]], false, false)
-- the loop, which the order check refuses: of at most 3 labels, its chains miss
-- `entry, loop, loop, exit`, a list of labels along edges to a `ret` (`Func.Chain.of_isChain`)
#guard (fnOf loopText).map (fun fn => (fn.forward, chainNames fn)) ==
  some (false, [["entry", "loop", "exit"]])
#guard (fnOf loopText).any fun fn => match fn.blocks.toList.map (·.label) with
  | [e, lp, x] => let l := [e, lp, lp, x]
    (l.zip l.tail).all (fun (a, b) => (fn.succs a).contains b) && fn.retAt x &&
      !fn.chains.contains l
  | _ => false

/-- The block checker's summary of label `u` of vadd_b1024.ll's kernel from its `phiCount`
(`summarizeAt` with `SState.exitAt`; the default summary, with no obligation, at a label with no
block or a block it refuses). -/
def sumAt (u : Nat) : Summary :=
  (summarizeAt false vadd1024.prog vadd1024.fn_0 u (phiCount vadd1024.fn_0 u)
    (fun σ tm => σ.exitAt vadd1024.fn_0 u tm)).getD default

/-- Whether each `Cond.bool` among the obligations of each block's summary (`sumAt`) is of node
13 at the entry block 6 and of a register `%(20 + j)`, `j < 8`, at every other block. -/
def boolsAt : Bool :=
  vadd1024.fn_0.blocks.toList.all fun b => (sumAt b.label).obls.all fun
    | .bool x => if b.label = 6 then decide (x = .node 13)
        else (List.range 8).any fun j => decide (x = .reg (20 + j))
    | _ => true

/-- **`PathGuard` along vadd_b1024.ll's chains at every valid launch of at most `2^21` blocks,
but for each block's `Cond.ok` and `Cond.mem` obligations**: `Func.guard_chains` at the block
checker's summaries `sumAt` and their obligations, from thread `k`'s start frame `f` at step
count 0 on every memory `M` (`Kernel.Foot.step_of_edges`' `hG` at the chains), for every valid
launch `L` with `L.grid .x ≤ 2^21` and a 32-bit word at argument 3. The function's checks hold
by `decide +kernel` (no call of a function with blocks, the 49 summaries, their exits entering
after the destinations' `phi`s, the entry block 6 without `phi`), and each `Cond.bool` at each
run's block entry by a theorem: at block 6 node 13's (`vadd1024_entry_bool`, `%3` kept along the
run by `FrameSteps.regs_param`), at every other block `%(20 + j)`'s (`vadd1024_cond_bool`; the
run has left block 6, `steps_trace`), `boolsAt` saying no other `Cond.bool` is an obligation. The
premise left (`hds`): every other obligation at every run's block entry, the access blocks'
`Cond.mem` and `Cond.ok` among them. One kernel; every such launch. -/
theorem vadd1024_guard_chains {L : Launch} {args : List Val} {m : Mem} {ch : Nat → Nat}
    {ω : Nat → Nat → Nat} {g : Grid} {cs : Nat → Ctx}
    (hs : Grid.start vadd1024.prog vadd1024.fn_0 L args m ch ω = .ok (g, cs)) (hL : L.Valid)
    (hg : L.grid .x ≤ 2 ^ 21) {b : BitVec 32} (h3 : args[3]? = some (.bits 32 b)) {k : Nat}
    (hk : k < g.threads.size) {M : Mem} {f : Frame} (hf : (Grid.thread g k).frames = [f])
    (hds : ∀ w t m' f', FrameSteps (cs k) ⟨[f], 0⟩ M w t m' → t.frames = [f'] →
      f'.fn = vadd1024.fn_0 → f'.pc = phiCount vadd1024.fn_0 f'.label →
      ∀ d ∈ (sumAt f'.label).obls, (∀ x, d ≠ .bool x) →
        d.Holds (Valuation.entry (cs k) t.k m' f')
          (vals (Valuation.entry (cs k) t.k m' f') (sumAt f'.label).nodes)) :
    ∀ p ∈ vadd1024.fn_0.chains.map (List.map fun u => (u, (sumAt u).obls, sumAt u)),
      PathGuard false (Valuation.entry (cs k) 0 M f) p := by
  obtain ⟨f₁, hf₁, hfn, hl, hp0, hr3⟩ := vadd1024_start hs hk h3
  obtain ⟨rfl, -⟩ := List.cons.inj (hf₁.symm.trans hf)
  obtain ⟨hP, -, hc, -⟩ := Grid.start_ctx hs k
  have hcta : (L.env k).sreg .ctaid .x < 2 ^ 21 := lt_of_lt_of_le (coord_lt _ (hL.grid_pos .x)) hg
  have hB : boolsAt = true := by decide +kernel
  refine Func.guard_chains (alloca := false) (contract := false) (ds := fun u => (sumAt u).obls)
    (S := sumAt) (t₀ := ⟨[f₁], 0⟩) hP (by decide +kernel)
    (Func.covers_summaries (alloca := false) (P := vadd1024.prog) (fn := vadd1024.fn_0)
      (contract := false) (p := phiCount vadd1024.fn_0) (by decide +kernel))
    (by decide +kernel) rfl hfn (by rw [hl]; decide +kernel) (by rw [hp0, hl]; decide +kernel) ?_
  intro w t m' f' h ht hfn' hp' d hd
  by_cases hb : ∃ x, d = .bool x
  swap
  · exact hds w t m' f' h ht hfn' hp' d hd fun x e => hb ⟨x, e⟩
  obtain ⟨x, rfl⟩ := hb
  obtain ⟨bk, hbk, hlbk⟩ : ∃ bk ∈ vadd1024.fn_0.blocks.toList, bk.label = f'.label := by
    cases hf' : vadd1024.fn_0.blocks.find? (·.label == f'.label) with
    | none =>
      have e : sumAt f'.label = default := by
        unfold sumAt summarizeAt
        rw [hf']
        rfl
      rw [e] at hd
      exact absurd hd List.not_mem_nil
    | some bk => exact ⟨bk, Array.mem_toList_iff.2 (Array.mem_of_find?_eq_some hf'),
        beq_iff_eq.1 (Array.find?_some
          (p := fun x : MojoProof.LLVM.Block => x.label == f'.label) hf')⟩
  have hx := List.all_eq_true.1 (List.all_eq_true.1 hB bk hbk) (.bool x) (by rw [hlbk]; exact hd)
  rw [hlbk] at hx
  obtain ⟨f'', h1, -, hhd, hlst, -⟩ := steps_trace h (f := f₁) (rest := []) rfl
  obtain ⟨rfl, -⟩ := List.cons.inj (ht.symm.trans h1)
  by_cases hl6 : f'.label = 6
  · simp only [hl6, ite_true, decide_eq_true_eq] at hx
    subst hx
    obtain ⟨S, hS, -, hbool⟩ := vadd1024_entry_bool
    have e : sumAt 6 = S := by
      unfold sumAt
      rw [show phiCount vadd1024.fn_0 6 = 0 by decide +kernel, hS]
      rfl
    obtain ⟨f₂, h2, hr⟩ := h.regs_param (f := f₁) (rest := []) rfl (by rw [hfn]; exact vadd1024_ssa)
      (by rw [hfn]; decide +kernel) (r := 3)
    obtain ⟨rfl, -⟩ := List.cons.inj (ht.symm.trans h2)
    rw [hl6, e]
    exact (hbool (V := Valuation.entry (cs k) t.k m' f') hL hc hP hfn' (hr.trans hr3)).2
  · simp only [hl6, ite_false, List.any_eq_true, List.mem_range, decide_eq_true_eq] at hx
    obtain ⟨j, hj, rfl⟩ := hx
    have hw : w.tail ≠ [] := by
      intro hnil
      cases w with
      | nil => cases hhd
      | cons a w =>
        simp only [List.tail_cons] at hnil
        subst hnil
        simp only [List.head?_cons, Option.some.injEq, List.getLast?_singleton] at hhd hlst
        exact hl6 (by rw [← hlst, hhd, hl])
    exact (vadd1024_cond_bool hL hc hP hcta hj h rfl ht hfn hl hp0 hw hr3).2 _

-- block 108 (a load of `x`) exits into its join 109, a block with one `phi`, by `Exit.phi`, so
-- `Kernel.footOf` refuses every chain through it (`Kernel.footOf_phi`)
#guard match (sumAt 108).exit with
  | .phi _ d₁ d₂ => d₁ == 109 && d₂ == 109 && phiCount vadd1024.fn_0 109 == 1
  | _ => false

/-- The chains of vadd_b1024.ll's kernel, each label `u` with `sumAt u`'s obligations and
`sumAt u` (the paths of `vadd1024_tree` and `vadd1024_guard_chains`). -/
def chainsAt : List (List (Nat × List Cond × Summary)) :=
  vadd1024.fn_0.chains.map (List.map fun u => (u, (sumAt u).obls, sumAt u))

/-- The entry block 6's summary `sumAt 6` on its edge to label `v` (`Summary.edge`; `sumAt 6`
when that has none), the first block of each chain read on its edges (`Kernel.edges`). -/
def entryEdge (v : Nat) : Summary := ((sumAt 6).edge vadd1024.fn_0 6 v).getD (sumAt 6)

/-- Whether at each successor `v` of the entry block 6 and each fuel up to 50 (a chain has at
most 49 labels, `Func.Chain.length_le`), `entryEdge v` exits by a two-way branch (`Exit.cond`,
`Exit.phi`) whose condition `Kernel.condDef` refuses in it with every parameter a scalar. -/
def entryRefused : Bool :=
  (vadd1024.fn_0.succs 6).all fun v => (List.range 51).all fun n =>
    match (entryEdge v).exit with
    | .cond c _ _ | .phi c _ _ => !Kernel.condDef vadd1024.prog vadd1024.fn_0 n
        (List.range vadd1024.fn_0.params.length) [entryEdge v] c
    | _ => false

-- `Kernel.condDef` reads the entry's compare `icmp slt` of node 4, `or disjoint` of
-- `shl ctaid.x, 10` and `tid.x & 127`, whose masks (`Kernel.bitsOf`: bits 10 to 40 and bits 0 to
-- 6) share no bit, and `%3`, at the fuel 50 of each successor's edge, so `entryRefused` fails
#guard !entryRefused && (vadd1024.fn_0.succs 6).all fun v => match (entryEdge v).exit with
  | .cond c _ _ | .phi c _ _ => Kernel.condDef vadd1024.prog vadd1024.fn_0 50
      (List.range vadd1024.fn_0.params.length) [entryEdge v] c
  | _ => false

-- the masks (`Kernel.bitsOf`, at 32 bits) of the entry's `%8 = shl ctaid.x, 10` and
-- `%10 = and tid.x, 127`: bits 10 to 31 (`ctaid.x`'s mask, bits 0 to 30, shifted by 10 and cut to
-- 32 bits) and bits 0 to 6
#guard ((sumAt 6).regs.lookup 8).map (Kernel.bitsOf vadd1024.prog vadd1024.fn_0 50 32 50
    [sumAt 6]) == some (2 ^ 32 - 2 ^ 10) &&
  ((sumAt 6).regs.lookup 10).map (Kernel.bitsOf vadd1024.prog vadd1024.fn_0 50 32 50
    [sumAt 6]) == some 127

-- a shift by `2 ^ 60` at 64 bits: `Kernel.bitsOf` compares the amount with the width before it
-- shifts and gives every bit below 64, so the word reader refuses an `or disjoint` of it and 1
-- (their masks share bit 0) at once, and the `shl` itself (`Kernel.binOk`: a shift by 64 or more
-- is `poison`)
#guard
  let S : Summary := { (default : Summary) with nodes :=
    [.bin .shl {} 64 (.int 64 1) (.int 64 (2 ^ 60)),
     .bin .or { disjoint := true } 64 (.node 0) (.int 64 1)] }
  Kernel.bitsOf vadd1024.prog vadd1024.fn_0 1 64 1 [S] (.node 0) == 2 ^ 64 - 1 &&
    Kernel.wordW vadd1024.prog vadd1024.fn_0 1 [] 2 [S] (.node 1) == none &&
    Kernel.wordW vadd1024.prog vadd1024.fn_0 1 [] 2 [S] (.node 0) == none

/-- vadd_b1024.ll's kernel with the entry's `%11 = or disjoint %8, %10` (`shl ctaid.x, 10` and
`tid.x & 127`) made `or disjoint %9, %10`: `tid.x` and `tid.x & 127`, which share the low 7 bits
of `tid.x`, so the `or` is `poison` at each thread whose `tid.x % 128` is not 0. -/
def ovFn : Func :=
  { vadd1024.fn_0 with blocks := vadd1024.fn_0.blocks.modify 0 fun b =>
      { b with stmts := b.stmts.map fun s => match s.res, s.inst with
          | some 11, .bin .or fl t (.loc 8) c => { s with inst := .bin .or fl t (.loc 9) c }
          | _, _ => s } }

/-- vadd_b1024.ll's program with `ovFn` for its kernel. -/
def ovProg : Program :=
  { vadd1024.prog with module := { vadd1024.prog.module with
      funcs := vadd1024.prog.module.funcs.map fun f =>
        if f.name == vadd1024.fn_0.name then ovFn else f } }

-- the mutant's entry statement `%11` is `or disjoint %9, %10`
#guard (ovFn.blocks[0]?.map fun b => b.stmts.toList.any fun s => s.res == some 11 &&
  match s.inst with
  | .bin .or fl _ (.loc 9) (.loc 10) => fl.disjoint
  | _ => false) == some true

/-- The block checker's summary of label `u` of `ovFn` from its `phiCount`. -/
def sumOv (u : Nat) : Summary :=
  (summarizeAt false ovProg ovFn u (phiCount ovFn u) (fun σ tm => σ.exitAt ovFn u tm)).getD
    default

/-- The chains of `ovFn`, each label `u` with `sumOv u`'s obligations and `sumOv u`. -/
def chainsOv : List (List (Nat × List Cond × Summary)) :=
  ovFn.chains.map (List.map fun u => (u, (sumOv u).obls, sumOv u))

/-- `ovFn`'s entry block's summary on its edge to label `v` (`Summary.edge`; `sumOv 6` when that
has none). -/
def ovEdge (v : Nat) : Summary := ((sumOv 6).edge ovFn 6 v).getD (sumOv 6)

/-- Whether at each successor `v` of `ovFn`'s entry block 6 and each fuel up to 50, `ovEdge v`
exits by a two-way branch (`Exit.cond`, `Exit.phi`) whose condition `Kernel.condDef` refuses in
it with every parameter a scalar. -/
def ovRefused : Bool :=
  (ovFn.succs 6).all fun v => (List.range 51).all fun n =>
    match (ovEdge v).exit with
    | .cond c _ _ | .phi c _ _ => !Kernel.condDef ovProg ovFn n
        (List.range ovFn.params.length) [ovEdge v] c
    | _ => false

/-- **`ovRefused` holds**, by `decide +kernel` of the entry block's two edges at 51 fuels: the
mutant's compare `icmp slt` of `or disjoint %9, %10` and `%3` is read by neither
`Kernel.condAtom`'s `icmp` case nor as a 1-bit word: the operands' masks (`Kernel.bitsOf`: `tid.x`
below `2 ^ 10`, `tid.x & 127` below `2 ^ 7`) share bits 0 to 6, so the word reader refuses the
`or disjoint`. -/
theorem ovRefused_eq : ovRefused = true := by decide +kernel

/-- The order check accepts `ovFn` (`Func.forward`). -/
theorem ovFn_forward : ovFn.forward = true := by decide +kernel

/-- Thread 0's 28 labels at vadd_b1024.ll's witness launch, `runW 0`'s (the `#guard` below
compares the whole list). -/
def labels0 : List Nat := [6, 108, 109, 112, 115, 118, 121, 124, 127, 130, 132, 133, 136, 139,
  142, 145, 148, 151, 154, 156, 157, 159, 161, 163, 165, 167, 169, 171]

-- `labels0` is thread 0's whole run at the witness launch (`runW 0`), and the mutant `ovFn` has
-- the original's blocks and edges: `ovFn_chain`'s membership and `ovRefused_eq`'s refusal are of
-- `ovFn`, whose graph is vadd_b1024.ll's
#guard (runW 0).map (·.1) == some labels0
#guard (vadd1024.fn_0.blocks.toList.map fun b => (b.label, vadd1024.fn_0.succs b.label)) ==
  (ovFn.blocks.toList.map fun b => (b.label, ovFn.succs b.label))

-- the launch check's bound on the block, `"nvvm.reqntid"="128"` (`Kernel.blockCap`), is below the
-- stride 1024, so the mask 127 keeps `tid.x` and 63 does not (`Kernel.maskCap`; the stride alone
-- keeps neither, `Kernel.maskLit`); the index reader takes the entry's `%11`, `or disjoint
-- (shl ctaid.x, 10), (and tid.x, 127)`, and none of `%12` to `%19`: `%12` to `%17` are
-- `or disjoint %11, 128 j` (a literal offset), `%18` is `or disjoint %9, %8` (the unmasked
-- `tid.x` first) and `%19` is `or %18, 896` (no `disjoint`), tests/triton/vadd_b1024.ll:12-19
#guard Kernel.blockCap vadd1024.prog.module vadd1024.fn_0 == some 128 &&
  Kernel.maskCap vadd1024.fn_0 (Kernel.blockCap vadd1024.prog.module vadd1024.fn_0) 127 &&
  !Kernel.maskCap vadd1024.fn_0 (Kernel.blockCap vadd1024.prog.module vadd1024.fn_0) 63 &&
  !Kernel.maskLit vadd1024.fn_0 127 &&
  ((sumAt 6).regs.lookup 11).map (Kernel.isGidx32 vadd1024.prog vadd1024.fn_0 50 [sumAt 6]) ==
    some true &&
  (List.range' 12 8).all fun r =>
    ((sumAt 6).regs.lookup r).map (Kernel.isGidx32 vadd1024.prog vadd1024.fn_0 50 [sumAt 6]) ==
      some false
-- at a kernel with `"nvvm.maxntid"="256"` and no `"nvvm.reqntid"`, argsort's bitonic step, the
-- bound is the limit's product
#guard Kernel.blockCap MojoProof.Kernels.bitonicT.prog.module MojoProof.Kernels.bitonicT.fn_0 ==
  some 256

-- `%11` is each thread's cell at a launch of the footprint's launch test, which asks the launch
-- check beside the index test (`Kernel.launchOf`): one block of 256 threads passes the index test
-- (`Kernel.idxTest`: 256 ≤ 1024 and 1024 < 2 ^ 31) and not the launch check
-- (`"nvvm.reqntid"="128"`), and there thread 128's cell is 128 where `%11`'s `tid.x & 127` is 0;
-- one block of 128 passes both
#guard Kernel.idxTest vadd1024.fn_0 (launch2 1 1 256 1) &&
  !(vadd1024.fn_0.checkLaunch vadd1024.prog.module (launch2 1 1 256 1).block
    vadd1024.fn_0.params.length).toBool &&
  !Kernel.launchOf vadd1024.prog vadd1024.fn_0 (launch2 1 1 256 1) &&
  Kernel.launchOf vadd1024.prog vadd1024.fn_0 (launch2 1 1 128 1) &&
  Kernel.cellOf vadd1024.fn_0 (launch2 1 1 256 1) 128 == 128 && 128 &&& 127 == 0
-- the launch test also asks a one-dimensional launch (`Kernel.oneD`): two blocks along `y` of
-- 128 threads pass the index test and the launch check, and there thread 128 (block `(0, 1)`,
-- `ctaid.x = 0`, `tid.x = 0`) has the cell 1024 where `%11` is 0
#guard Kernel.idxTest vadd1024.fn_0 (launch2 1 2 128 1) &&
  (vadd1024.fn_0.checkLaunch vadd1024.prog.module (launch2 1 2 128 1).block
    vadd1024.fn_0.params.length).toBool &&
  !Kernel.oneD (launch2 1 2 128 1) &&
  !Kernel.launchOf vadd1024.prog vadd1024.fn_0 (launch2 1 2 128 1) &&
  ((launch2 1 2 128 1).env 128).sreg .ctaid .x == 0 &&
  ((launch2 1 2 128 1).env 128).sreg .tid .x == 0 &&
  Kernel.cellOf vadd1024.fn_0 (launch2 1 2 128 1) 128 == 1024

/-- A kernel `@k` with the literal stride 1024 (the `shl` of `ctaid.x` by 10, `Kernel.fnStride`)
and the attribute group `#0 = { "nvvm.maxntid"="4,32" }`, and, when `ann`, the
`!nvvm.annotations` entry `!{ptr @k}`, which lists no key. -/
def capText (ann : Bool) : String :=
  "define ptx_kernel void @k(ptr addrspace(1) %0) #0 {\n  \
  %2 = tail call i32 @llvm.nvvm.read.ptx.sreg.ctaid.x()\n  %3 = shl i32 %2, 10\n  ret void\n}\n\
  declare i32 @llvm.nvvm.read.ptx.sreg.ctaid.x()\n\
  attributes #0 = { \"nvvm.maxntid\"=\"4,32\" }\n" ++
  (if ann then "!nvvm.annotations = !{!0}\n!0 = !{ptr @k}\n" else "")

/-- The module the parser gives `capText ann` and its first function, `@k` (`none` if the parser
refuses the text). -/
def capMod (ann : Bool) : Option (Module × Func) :=
  (parse (capText ann).toUTF8).toOption.bind fun m => m.funcs[0]?.map (m, ·)

-- at `"nvvm.maxntid"="4,32"` the bound on the block (`Kernel.blockCap`) is the extents' product
-- 128, not the `x` extent 4: the launch check admits a block of 128 by 1, so the mask 127 keeps
-- `tid.x` and 3 does not (`Kernel.maskCap`); the same with the entry `!{ptr @k}`, which gives no
-- annotation pair (`Func.annots` is `.ok []`)
#guard [false, true].all fun ann => (capMod ann).any fun (m, f) =>
  (f.annots m).toOption == some [] && Kernel.fnStride f == some 1024 &&
    Kernel.blockCap m f == some 128 &&
    (f.checkLaunch m (launch2 1 1 128 1).block f.params.length).toBool &&
    Kernel.maskCap f (Kernel.blockCap m f) 127 && !Kernel.maskCap f (Kernel.blockCap m f) 3

-- read on its edges at `sumAt`, `labels0` alone, whose access blocks are 108, 132 and 156 (the
-- loads of `x` and `y` and the store of `out` at `sext %11`), gets a footprint: every branch
-- condition on it is read (`Kernel.pathConds` with every parameter a scalar), and its accesses at
-- the index `%11`: `x` and `y` read and `out` written, each of `4 * %3` bytes, with the scalar
-- `%3` below `2 ^ 31`
#guard
  let p := Kernel.edges vadd1024.fn_0 (labels0.map fun u => (u, (sumAt u).obls, sumAt u))
  Kernel.fnStride vadd1024.fn_0 == some 1024 &&
    Kernel.pathConds vadd1024.prog vadd1024.fn_0 (p.length + 1)
      (List.range vadd1024.fn_0.params.length) [] p &&
    (Kernel.footOf vadd1024.prog vadd1024.fn_0 [p]).map (fun F =>
      (F.bufs.map fun e => (e.param, e.reads, e.writes, e.extent),
        F.scalars.map fun c => (c.param, c.width, c.bound))) ==
      some ([(0, true, false, .mul (.word 3) (.const 4)),
        (1, true, false, .mul (.word 3) (.const 4)), (2, false, true, .mul (.word 3) (.const 4))],
        [(3, 32, 2 ^ 31)])
-- a chain through an access at `%12` gets no footprint: thread 0's run at `n = 129` and blocks of
-- 4096 bytes (`startOf 129 4096`, at most 400 steps), read on its edges at `sumAt`, passes the
-- guards `%20` and `%21` and takes block 111 (the load of `x` at `sext %12`); every branch
-- condition on it is read (`Kernel.pathConds`), and `Kernel.footOf` of that one path is `none`,
-- since the index reader does not take `%12`
#guard (match startOf 129 4096 with
    | .ok (g, cs) => if 0 < g.threads.size then frameSteps? (cs 0) 400 (Grid.thread g 0) g.mem
      else none
    | .error _ => none : Option (List Nat × Thread × Mem)).any fun r =>
  let p := Kernel.edges vadd1024.fn_0 (r.1.map fun u => (u, (sumAt u).obls, sumAt u))
  r.1.contains 111 &&
    Kernel.pathConds vadd1024.prog vadd1024.fn_0 (p.length + 1)
      (List.range vadd1024.fn_0.params.length) [] p &&
    (Kernel.footOf vadd1024.prog vadd1024.fn_0 [p]).isNone

/-- **`labels0` is one of `ovFn`'s chains**: it starts at the first block's label 6, follows
`ovFn`'s edges and ends at a block ending in `ret` (`Func.Chain.of_isChain`, each edge by
`decide +kernel`), so it is in `Func.chains` (`Func.mem_chains`). -/
theorem ovFn_chain : labels0 ∈ ovFn.chains := by
  cases hb : ovFn.blocks[0]? with
  | none => exact absurd hb (by decide +kernel)
  | some b =>
    have hl : b.label = 6 := by
      have e : ovFn.blocks[0]?.map (·.label) = some 6 := by decide +kernel
      rw [hb] at e
      exact Option.some.inj e
    have hc : Func.Chain ovFn 6 labels0 :=
      Func.Chain.of_isChain rfl (by
        simp only [labels0, List.isChain_cons_cons, List.isChain_singleton, and_true, Func.Edge]
        repeat' apply And.intro
        all_goals decide +kernel) ⟨171, rfl, by decide +kernel⟩
    exact Func.mem_chains ovFn_forward hb (by rw [hl]; exact hc)

/-- **An overlapping `or disjoint` gives no footprint**: `Kernel.footOf` at `ovFn`'s chains read
on their edges gives `none`, without reading its 2^24 chains: `ovFn_chain` is a member of
`Func.chains`, which starts with the entry block 6 and an edge to a successor `v`
(`Func.chain_of_mem_chains`; block 6 ends in no `ret`), so the paths have one starting with
`ovEdge v`, and at its fuel, at most 50 (`Func.Chain.length_le` at `ovFn_forward`, 49 blocks),
its branch's condition is refused at every parameter (`ovRefused_eq`), so
`Kernel.footOf_none_of_cond`. The regression of `Kernel.wordWith`'s `or disjoint` rule: its
operands' masks must share no bit. One kernel. -/
theorem ov_foot_none :
    Kernel.footOf ovProg ovFn (chainsOv.map (Kernel.edges ovFn)) = none := by
  obtain ⟨w, hw⟩ : ∃ w, w ∈ ovFn.chains := ⟨_, ovFn_chain⟩
  obtain ⟨b, hb, hc⟩ := Func.chain_of_mem_chains hw
  have hb6 : b.label = 6 := by
    have e : ovFn.blocks[0]?.map (·.label) = some 6 := by decide +kernel
    rw [hb] at e
    exact Option.some.inj e
  rw [hb6] at hc
  have hlen := hc.length_le ovFn_forward
  have hsz : ovFn.blocks.size = 49 := by decide +kernel
  cases hc with
  | ret hr => exact absurd hr (by decide +kernel)
  | edge he hc' =>
    rename_i v c'
    have hl : ∀ p : List (Nat × List Cond × Summary),
        (Kernel.edges ovFn p).length = p.length := by
      intro p
      induction p with
      | nil => rfl
      | cons a p ih =>
        obtain ⟨l, ds, S⟩ := a
        simp only [Kernel.edges, List.length_cons, ih]
    obtain ⟨c'', rfl⟩ := hc'.eq_cons
    have hp : (6, (sumOv 6).obls, ((sumOv 6).edge ovFn 6 v).getD (sumOv 6)) ::
        Kernel.edges ovFn ((v :: c'').map fun u => (u, (sumOv u).obls, sumOv u)) ∈
          chainsOv.map (Kernel.edges ovFn) :=
      List.mem_map.2 ⟨_, List.mem_map.2 ⟨_, hw, rfl⟩, rfl⟩
    have h1 := List.all_eq_true.1 (List.all_eq_true.1 ovRefused_eq v he)
      (((6, (sumOv 6).obls, ((sumOv 6).edge ovFn 6 v).getD (sumOv 6)) ::
        Kernel.edges ovFn ((v :: c'').map fun u => (u, (sumOv u).obls, sumOv u))).length + 1)
      (List.mem_range.2 (by
        rw [List.length_cons, hl, List.length_map]
        simp only [List.length_cons, hsz] at hlen ⊢
        omega))
    simp only [ovEdge] at h1
    rcases hx : (((sumOv 6).edge ovFn 6 v).getD (sumOv 6)).exit with
      _ | ⟨c, d, e⟩ | _ | ⟨c, d, e⟩
    · simp [hx] at h1
    · exact Kernel.footOf_none_of_cond hp (Or.inl hx)
        (by simpa only [hx, Bool.not_eq_true'] using h1)
    · simp [hx] at h1
    · exact Kernel.footOf_none_of_cond hp (Or.inr hx)
        (by simpa only [hx, Bool.not_eq_true'] using h1)

/-- **vadd_b1024.ll's checks of `Kernel.safe_of_chains` but the footprint's**, at the summaries
`sumAt` and their obligations, by `decide +kernel` of the 49 blocks, their 72 edges, the kernel's
check and its globals: no block's summary allocates (`hA`), each edge passes the edges' test
(`hE`, `Func.edgesOkBy`), no block that ends in a `ret` exits by `Exit.phi` (`hr`), the kernel
passes its check (`hf`) and the module has no global (`hg`). The order check (`hw`), the
summaries (`hb`), the entry block without `phi` (`h0`) and the exits entering after the `phi`s
(`he`) are checked in `vadd1024_tree` and `vadd1024_guard_chains`; no instance of `hF`
is proved here, so none of `hL` and `hP`, which are of the footprint. One kernel; it
names no launch. -/
theorem vadd1024_checks :
    vadd1024.fn_0.blocks.toList.all (fun b => !SEff.allocates (sumAt b.label).effs) = true ∧
    vadd1024.fn_0.edgesOkBy (fun u => (sumAt u).obls) sumAt = true ∧
    vadd1024.fn_0.blocks.toList.all (fun b =>
      !vadd1024.fn_0.retAt b.label || !((sumAt b.label).exit matches .phi ..)) = true ∧
    vadd1024.fn_0.check vadd1024.prog.module = .ok () ∧
    ∀ g ∈ vadd1024.prog.module.globals.toList,
      g.addrSpace = 3 ∧ (g.init = none ∧ g.isConst = false ∨ g.init = some .undef) := by
  have hg : vadd1024.prog.module.globals.toList.length = 0 := by decide +kernel
  exact ⟨by decide +kernel, by decide +kernel, by decide +kernel, isOk_unit (by decide +kernel),
    fun _ h => absurd (List.length_pos_of_mem h) (by omega)⟩

/-- **`Kernel.safe_of_chains` with every premise met, at one launch**: vector_addition's chains
(`MojoProof.Kernels.vadd`: blocks 4, 21, 22 and 31, two chains, no `phi`) at the block checker's
summaries read on their edges are its paths `Kernels.vadd.paths` (`decide +kernel`), whose
footprint is `vaddF` (`vaddF_of`), and at the launch, arguments and memory of `mojo_foot`'s
witness (`vadd_safe_tree.wit`: one thread, zero-filled buffers) the kernel is safe; every other
premise by `decide +kernel`. One kernel, one launch. -/
theorem vadd_safe_of_chains {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop} :
    let S := fun u => (summarizeAt false MojoProof.Kernels.vadd.prog
      MojoProof.Kernels.vadd.fn_0 u (phiCount MojoProof.Kernels.vadd.fn_0 u)
      (fun σ tm => σ.exitAt MojoProof.Kernels.vadd.fn_0 u tm)).getD default
    Kernel.footOf MojoProof.Kernels.vadd.prog MojoProof.Kernels.vadd.fn_0
      ((MojoProof.Kernels.vadd.fn_0.chains.map (List.map fun u => (u, (S u).obls, S u))).map
        (Kernel.edges MojoProof.Kernels.vadd.fn_0)) = some MojoProof.Kernels.vaddF ∧
    ∃ L args m, MojoProof.Kernels.vaddF.launch L = true ∧
      MojoProof.Kernels.vaddF.Pre MojoProof.Kernels.vadd.fn_0
        MojoProof.Kernels.vadd.prog.layout args m ∧
      Kernel.Safe MojoProof.Kernels.vadd.prog MojoProof.Kernels.vadd.fn_0 L args m adm
        (fun m => some m.blocks) := by
  intro S
  have hc : (MojoProof.Kernels.vadd.fn_0.chains.map (List.map fun u => (u, (S u).obls, S u))).map
      (Kernel.edges MojoProof.Kernels.vadd.fn_0) = MojoProof.Kernels.vadd.paths := by
    decide +kernel
  have hF := hc ▸ MojoProof.Kernels.vaddF_of
  have h0 : MojoProof.Kernels.vadd.fn_0.blocks[0]?.map
      (fun b => phiCount MojoProof.Kernels.vadd.fn_0 b.label) = some 0 := by decide +kernel
  have hg : MojoProof.Kernels.vadd.prog.module.globals.toList.length = 0 := by decide +kernel
  obtain ⟨hL, hP⟩ := MojoProof.Kernels.vadd_safe_tree.wit
  exact ⟨hF, _, _, _, hL, hP, Kernel.safe_of_chains (by decide +kernel)
    (Option.map_eq_some_iff.1 h0) (Func.covers_summaries (alloca := false)
      (P := MojoProof.Kernels.vadd.prog) (fn := MojoProof.Kernels.vadd.fn_0) (contract := false)
      (p := phiCount MojoProof.Kernels.vadd.fn_0) (by decide +kernel))
    (by decide +kernel) (by decide +kernel) (by decide +kernel) (by decide +kernel) hF hL hP
    (isOk_unit (by decide +kernel)) fun _ h => absurd (List.length_pos_of_mem h) (by omega)⟩

/-- A function whose entry goes to `a`, which goes to `j`, which returns, and a block `dead`, which
no edge enters, going to `j`. -/
def deadText : String :=
  "define void @f() {\nentry:\n  br label %a\na:\n  br label %j\ndead:\n  br label %j\nj:\n  \
  ret void\n}\n"

/-- `Func.doms` of function `fn`, each label by its name. -/
def domNames (fn : Func) : List (String × List String) :=
  fn.doms.map fun (u, l) => (fn.names.getD u "", l.map (fn.names.getD · ""))

-- `dead`, which no path from the entry reaches, has no entry and leaves `j`'s labels `entry, a`
#guard (fnOf deadText).map (fun fn => (fn.forward, domNames fn)) ==
  some (true, [("entry", []), ("a", ["entry"]), ("j", ["entry", "a"])])
-- the diamond: `j`'s labels before it on both chains are `entry`'s
#guard (fnOf diamondText).map domNames ==
  some [("entry", []), ("a", ["entry"]), ("b", ["entry"]), ("j", ["entry"])]

/-- vadd_b1024.ll's labels before each label, as `Func.doms` computes them (not proved to be its
dominators). -/
def domAt (u : Nat) : List Nat := (vadd1024.fn_0.doms.lookup u).getD []

-- each of the 49 blocks has an entry
#guard vadd1024.fn_0.doms.length == 49

/-- `Kernel.footBlocks` at vadd_b1024.ll at the maps `[]`, `domAt` and the summaries `sumAt`. -/
def blocksF : Option Kernel.Foot :=
  Kernel.footBlocks vadd1024.prog vadd1024.fn_0 [] domAt (fun u => (sumAt u).obls) sumAt

/-- The path `Kernel.footBlocks` reads for the block labelled `u`, read on its edges. -/
def blockPath (u : Nat) : List (Nat × List Cond × Summary) :=
  Kernel.edges vadd1024.fn_0 ((domAt u ++ [u]).map fun v => (v, (sumAt v).obls, sumAt v))

-- each block's path runs along edges from the entry block 6; the deepest has 24 labels before it
#guard vadd1024.fn_0.blocks.toList.all fun b => match domAt b.label ++ [b.label] with
  | [] => false
  | u :: l => u == 6 && ((u :: l).zip l).all fun e => (vadd1024.fn_0.succs e.1).contains e.2
#guard (vadd1024.fn_0.blocks.toList.map fun b => (domAt b.label).length).max? == some 24
/-- The reader gives no footprint at vadd_b1024.ll: `Kernel.pathAccs` refuses the path of its
fourth block, labelled 111, the load of `x` at `sext %12`, `%11` with the literal offset 128
(`Kernel.footBlocks_block`). -/
theorem blocksF_none : blocksF = none := by
  cases h : blocksF with
  | none => rfl
  | some F =>
    unfold blocksF at h
    exact absurd (Kernel.footBlocks_block h (List.getElem_mem
      (by decide +kernel : 3 < vadd1024.fn_0.blocks.toList.length))).1 (by decide +kernel)
-- `Kernel.pathAccs` refuses the path of each of the 21 blocks with an access at `%12` to `%19`
-- (`%11` with a literal offset, which the index reader does not take) and only those; the three
-- at `%11`, blocks 108, 132 and 156, are read
#guard vadd1024.fn_0.blocks.toList.all fun b =>
  (Kernel.pathAccs vadd1024.prog vadd1024.fn_0 ((blockPath b.label).length + 1) [] [] []
    (blockPath b.label)).isNone ==
    (!(sumAt b.label).effs.isEmpty && !([108, 132, 156].contains b.label))
#guard (vadd1024.fn_0.blocks.toList.filter fun b => !(sumAt b.label).effs.isEmpty).length == 24
-- so does `Kernel.footOf` at the maps `[]`: it refuses the chain through all 49 blocks in order
#guard match vadd1024.fn_0.blocks.toList.map (·.label) with
  | [] => false
  | u :: l => vadd1024.fn_0.retAt ((u :: l).getLast (by simp)) &&
      ((u :: l).zip l).all (fun e => (vadd1024.fn_0.succs e.1).contains e.2) &&
      (Kernel.pathAccs vadd1024.prog vadd1024.fn_0 50 [] [] [] (Kernel.edges vadd1024.fn_0
        ((u :: l).map fun v => (v, (sumAt v).obls, sumAt v)))).isNone

/-- The first access of vadd_b1024.ll's block labelled `u` on the block's path from the entry
(`blockPath`), as `Kernel.pathAccs` reads it: the context of the operands of its
`getelementptr`, the index, the conditions taken before the block (`Kernel.guardsTo`) and the
fuel `Kernel.pathAccs` is given in the `#guard` above. `none` when the block has no such
access. -/
def accIdx (u : Nat) : Option (List Summary × SVal × List (List Summary × SVal × Bool) × Nat) :=
  let ctx := ((blockPath u).map (·.2.2)).reverse
  let f := (blockPath u).length + 1
  let gep : SVal → Option (List Summary × SVal × List (List Summary × SVal × Bool) × Nat) :=
    fun p => match Kernel.nodeOf f ctx p with
      | some (c₁, .gep _ _ _ i) => some (c₁, i, Kernel.guardsTo [] [] u (blockPath u).dropLast, f)
      | _ => none
  (sumAt u).effs.findSome? fun e => match e with
    | .load _ _ p => gep p
    | .store _ _ _ p => gep p
    | _ => none

-- what the footprint at vadd_b1024.ll (the race step's premise `Kernel.footOf … = some F`) is
-- blocked on, at the first value the reader refuses: block 111 loads `x` at `sext %12`, `%12`
-- being `or disjoint i32 %11, 128` (tests/triton/vadd_b1024.ll:12). Its first operand `%11` is
-- the index `Kernel.isGidx32` takes, an `or`, where `Kernel.isStride32` matches only the `mul`
-- or `shl` of `ctaid.x`, so `Kernel.isGidx32` is false at `%12` and `Kernel.indexKey` gives none;
-- so does `Kernel.guardCnt`, which keys the index by `Kernel.indexKey` first, and so do the xor
-- reader `Kernel.xorCnt` (no `xor`) and the bounded-read fallback `Kernel.idxUbMaps` at the maps
-- `[]` (the index a defined word all the same): `Kernel.accOf` refuses the load. The reading it
-- needs: the global index plus a literal offset, in either order of the index's operands
-- (`Kernel.offKey`, MojoProof/Kernels/FootRead.lean), as `Kernel.guardCnt`'s key, with the offsets
-- each buffer is read at kept in `Kernel.FootBuf`, so that the race step's exclusivity holds at
-- offsets (`Kernel.Foot.Excl.of_offPair`). Block 108's load of `x` at `sext %11` is read.
#guard match accIdx 111 with
  | some (c₁, i, gs, f) =>
    (match Kernel.nodeOf f c₁ i with
      | some (c₂, .cast .sext 64 a) => match Kernel.nodeOf f c₂ a with
        | some (c₃, .bin .or _ 32 p (.int 32 128)) =>
          Kernel.isGidx32 vadd1024.prog vadd1024.fn_0 f c₃ p &&
            !Kernel.isStride32 vadd1024.prog vadd1024.fn_0 f c₃ p &&
            !Kernel.isGidx32 vadd1024.prog vadd1024.fn_0 f c₂ a
        | _ => false
      | _ => false) &&
    (Kernel.indexKey vadd1024.prog vadd1024.fn_0 f c₁ i).isNone &&
    (Kernel.guardCnt vadd1024.prog vadd1024.fn_0 f gs 1 4 c₁ i).isNone &&
    (Kernel.xorCnt vadd1024.prog vadd1024.fn_0 f gs 1 4 c₁ i).isNone &&
    Kernel.wordWith vadd1024.prog vadd1024.fn_0 f (Kernel.defArgs vadd1024.fn_0) true 64 c₁ i ==
      some 64 &&
    (Kernel.idxUbMaps vadd1024.prog vadd1024.fn_0 f [] gs 64 c₁ i).isNone
  | none => false
#guard (accIdx 108).any fun (c₁, i, gs, f) =>
  (Kernel.guardCnt vadd1024.prog vadd1024.fn_0 f gs 1 4 c₁ i).isSome

/-- The block checker's summary of vector_addition's block labelled `u` from its `phiCount`. -/
def sumV (u : Nat) : Summary :=
  (summarizeAt false MojoProof.Kernels.vadd.prog MojoProof.Kernels.vadd.fn_0 u
    (phiCount MojoProof.Kernels.vadd.fn_0 u)
    (fun σ tm => σ.exitAt MojoProof.Kernels.vadd.fn_0 u tm)).getD default

/-- `Kernel.footBlocks` at vector_addition at the maps `[]`, `Func.doms` and the summaries
`sumV`. -/
def blocksV : Option Kernel.Foot :=
  Kernel.footBlocks MojoProof.Kernels.vadd.prog MojoProof.Kernels.vadd.fn_0 []
    (fun u => (MojoProof.Kernels.vadd.fn_0.doms.lookup u).getD []) (fun u => (sumV u).obls) sumV

/-- At vector_addition the reader gives a footprint: `Kernel.footBlocks_block`'s premise holds. -/
theorem blocksV_some : ∃ F, blocksV = some F := Option.isSome_iff_exists.1 (by decide +kernel)

-- at vector_addition the reader gives the buffers and scalars of `vaddF`
#guard blocksV.any fun F =>
  F.bufs.map (fun e => (e.param, e.reads, e.writes)) ==
    MojoProof.Kernels.vaddF.bufs.map (fun e => (e.param, e.reads, e.writes)) &&
  F.scalars.map (·.param) == MojoProof.Kernels.vaddF.scalars.map (·.param)

/-- vector_addition's block labelled `u` (the default block if none is). -/
def blockV (u : Nat) : MojoProof.LLVM.Block :=
  (MojoProof.Kernels.vadd.fn_0.blocks.find? (·.label == u)).getD default

/-- **The detour**: vector_addition with its block 22 (the text's `%30`, entered when `%20`,
`i < n`, is false) branching to the store block 21 instead of the `ret` block 31, in the order 4,
22, 21, 31: `entry: if i < n then store else detour`, `detour → store`. -/
def detourFn : Func :=
  { MojoProof.Kernels.vadd.fn_0 with
    blocks := #[blockV 4, { blockV 22 with term := .br 21 }, blockV 21, blockV 31] }

/-- vector_addition's program with `detourFn` for its kernel. -/
def detourProg : Program :=
  { MojoProof.Kernels.vadd.prog with module := { MojoProof.Kernels.vadd.prog.module with
      funcs := MojoProof.Kernels.vadd.prog.module.funcs.map fun f =>
        if f.name == MojoProof.Kernels.vadd.fn_0.name then detourFn else f } }

/-- The block checker's summary of the detour's block labelled `u` from its `phiCount`. -/
def sumD (u : Nat) : Summary :=
  (summarizeAt false detourProg detourFn u (phiCount detourFn u)
    (fun σ tm => σ.exitAt detourFn u tm)).getD default

/-- `Kernel.footBlocks` at the detour at the maps `[]`, `Func.doms` and the summaries `sumD`. -/
def blocksD : Option Kernel.Foot :=
  Kernel.footBlocks detourProg detourFn [] (fun u => (detourFn.doms.lookup u).getD [])
    (fun u => (sumD u).obls) sumD

/-- The footprint `blocksD` gives (the empty footprint if it gives none). -/
def detourF : Kernel.Foot :=
  blocksD.getD { bufs := [], scalars := [], launch := fun _ => false, maps := [] }

/-- One block of 5 threads. -/
def launchD : Launch := launch2 1 1 5 1

/-- vector_addition's arguments at count 4: the blocks 1, 2 and 3 and `n = 4`. -/
def argsD : List Val := MojoProof.Kernels.vadd.args 1 2 3 (BitVec.ofNat 32 4)

/-- Thread `k`'s labels from the start at `launchD`, `argsD` and memory `m` (choice and oracle
0) to its `ret` (`frameSteps?`, at most 200 steps), if the start succeeds and the run does not
fault. -/
def runD (m : Mem) (k : Nat) : Option (List Nat) :=
  match Grid.start detourProg detourFn launchD argsD m (fun _ => 0) (fun _ _ => 0) with
  | .ok (g, cs) => if k < g.threads.size then
      (frameSteps? (cs k) 200 (Grid.thread g k) g.mem).map (·.1) else none
  | .error _ => none

-- the order check accepts the detour, whose chains are `[4, 21, 31]` and `[4, 22, 21, 31]`;
-- `Func.doms` gives the store block 21 the entry 4 alone, so its path is `[4, 21]`, read on the
-- edge where `%20` is true
#guard detourFn.forward
#guard detourFn.doms == [(4, []), (22, [4]), (21, [4]), (31, [4, 21])]
#guard detourFn.chains == [[4, 21, 31], [4, 22, 21, 31]]
-- `Kernel.footOf` refuses the chains read on their edges; `Kernel.footBlocks` gives `vaddF`'s
-- buffers and scalars
#guard (Kernel.footOf detourProg detourFn ((detourFn.chains.map
  (List.map fun u => (u, (sumD u).obls, sumD u))).map (Kernel.edges detourFn))).isNone
#guard blocksD.any fun F => F.bufs == MojoProof.Kernels.vaddF.bufs &&
  F.scalars == MojoProof.Kernels.vaddF.scalars
-- at `n = 4` thread 4 runs through the detour to the store, which on `mem4`'s output of 4 floats
-- faults; thread 3 takes the guarded edge
#guard runD MojoProofTest.Kernel.mem5 4 == some [4, 22, 21, 31]
#guard runD MojoProofTest.Kernel.mem4 4 == none
#guard runD MojoProofTest.Kernel.mem4 3 == some [4, 21, 31]

/-- **`Kernel.footBlocks` gives a footprint at the detour**, `detourF` (`decide +kernel`). -/
theorem blocksD_eq : blocksD = some detourF := by
  have h : blocksD.isSome = true := by decide +kernel
  unfold detourF
  cases hb : blocksD with
  | none => rw [hb] at h; cases h
  | some F => rfl

/-- **The detour's footprint admits a launch with a thread past the count**: `detourF`'s launch
test accepts one block of 5 threads, and `MojoProofTest.Kernel.mem4` (inputs of 5 floats, an
output of 4) with count 4 meets `detourF.Pre` (`Kernel.Foot.pre?_sound`, evaluated). -/
theorem detourF_pre : detourF.launch launchD = true ∧
    detourF.Pre detourFn detourProg.layout argsD MojoProofTest.Kernel.mem4 :=
  ⟨by decide +kernel, Kernel.Foot.pre?_sound MojoProofTest.Kernel.pre4.closed.above
    (by decide +kernel)⟩

/-- **The detour is not safe there**: at `launchD`, `argsD` and `MojoProofTest.Kernel.mem4`,
for every admission that admits choice and oracle 0, thread 4 (`i = 4`, not below `n = 4`) runs
through block 22 to the store and writes past the output (`Kernel.replay_unsafe`, the replay by
`decide +kernel`). -/
theorem detour_unsafe {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop}
    (hadm : adm MojoProofTest.Kernel.ch₀ MojoProofTest.Kernel.ω₀) :
    ¬ Kernel.Safe detourProg detourFn launchD argsD MojoProofTest.Kernel.mem4 adm
      (fun m => some m.blocks) :=
  Kernel.replay_unsafe (fuel := 100) (phases := 3) (by decide +kernel) hadm

/-- **`Kernel.safe_of_chains` with the blocks' footprint for `hF`**: its statement at the
conditions `(S u).obls`, with `Kernel.footOf` at the chains replaced by `Kernel.footBlocks` at the
labels `Func.doms` gives, which reads one path per block and asks nothing of the edges a run takes
into it. -/
def SafeOfBlocks : Prop :=
  ∀ (prog : Program) (fn : Func) (S : Nat → Summary) (F : Kernel.Foot) (L : Launch)
    (args : List Val) (m : Mem) (adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop),
    fn.forward = true →
    (∃ b, fn.blocks[0]? = some b ∧ phiCount fn b.label = 0) →
    (∀ b ∈ fn.blocks.toList, coversAt false prog fn b.label (phiCount fn b.label)
      (fun σ tm => σ.exitAt fn b.label tm) (S b.label).obls (S b.label) false = true) →
    fn.entersAfter S = true →
    fn.blocks.toList.all (fun b => !SEff.allocates (S b.label).effs) = true →
    fn.edgesOkBy (fun u => (S u).obls) S = true →
    fn.blocks.toList.all (fun b =>
      !fn.retAt b.label || !((S b.label).exit matches .phi ..)) = true →
    Kernel.footBlocks prog fn [] (fun u => (fn.doms.lookup u).getD []) (fun u => (S u).obls) S =
      some F →
    F.launch L = true → F.Pre fn prog.layout args m →
    fn.check prog.module = .ok () →
    (∀ g ∈ prog.module.globals.toList,
      g.addrSpace = 3 ∧ (g.init = none ∧ g.isConst = false ∨ g.init = some .undef)) →
    prog.entry fn.name = some fn →
    sharedFits prog.layout prog.module.globals.toList L.dynShared = true →
    Kernel.Safe prog fn L args m adm (fun m => some m.blocks)

/-- **Dominators do not justify the blocks' footprint**: `SafeOfBlocks` is false, at the detour,
whose every premise but safety holds (`blocksD_eq`, `detourF_pre`, the checks by
`decide +kernel`) and which is not safe (`detour_unsafe`). The edge `%20` guards dominates no
access; the store's path `[4, 21]` is read with it. One function, one launch. -/
theorem not_safeOfBlocks : ¬ SafeOfBlocks := fun H => by
  have h0 : detourFn.blocks[0]?.map (fun b => phiCount detourFn b.label) = some 0 := by
    decide +kernel
  have hg : detourProg.module.globals.toList.length = 0 := by decide +kernel
  exact detour_unsafe (adm := fun ch ω => ch = MojoProofTest.Kernel.ch₀ ∧
      ω = MojoProofTest.Kernel.ω₀) ⟨rfl, rfl⟩
    (H detourProg detourFn sumD detourF launchD argsD MojoProofTest.Kernel.mem4 _
      (by decide +kernel) (Option.map_eq_some_iff.1 h0)
      (Func.covers_summaries (alloca := false) (P := detourProg) (fn := detourFn)
        (contract := false) (p := phiCount detourFn) (by decide +kernel))
      (by decide +kernel) (by decide +kernel) (by decide +kernel) (by decide +kernel) blocksD_eq
      detourF_pre.1 detourF_pre.2 (isOk_unit (by decide +kernel))
      (fun _ h => absurd (List.length_pos_of_mem h) (by omega)) (by mojo_entry) rfl)

end MojoProofTest.DagChain
