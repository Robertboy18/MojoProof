module

public import GPUCoreTest.RoundsVar
public import TorchLean.CUDA.Kernel.Block

/-! # TorchLean's two-round shared copy on every execution the GPU contracts allow (F1, B301)

TorchLean's block semantics (`TorchLean.Kernel.Block.Program.runBlock`,
.lake/packages/TorchLean/TorchLean/CUDA/Kernel/Block.lean) runs a round as: every lane stages its
writes into shared storage, then every lane steps reading the storage those writes leave. That a
barrier publishes the writes is assumed there: the semantics applies all of a round's writes
before any lane's step reads. This module states, for TorchLean's two-round shared copy, that
the executions the GPU contracts allow give each read the value `runBlock` gives, as the abstract
machine's round value theorem (GPUCoreTest/RoundsMulti.lean's `v_self_all`, from
`Par.Rounds.round_value` over `Par.ExecGraph`) at the contracts' instances, PTX95 and the HSA
model, not as a theorem of its own about one GPU.

* `copyB α n m`: the two-round shared copy as a TorchLean block program of `n` lanes and one
  shared array of `m` slots. In each of its two rounds the lane `ℓ` of the block `b` stages the
  input `0` at its thread index into the shared slot `ℓ` (the thread index modulo `n`) and its
  step reads the shared slot `n - 1 - ℓ`, the mirrored lane's; it stores its last read at its
  thread index. Its round program, the memory and barrier steps of a round, is
  GPUCoreTest/Rounds.lean's `swap n` (the lane `ℓ` writes the location `ℓ` and reads the
  location `n - 1 - ℓ`), and its fragment program is `sQ md (swap n) m` (one-byte accesses into
  `m` bytes; `md = 1` PTX95, `md = 2` the HSA model's fenced form).
* `copy_runBlock` (every `n`, `m ≥ n`, block `b` with `(b + 1) * n < 2 ^ 64`, arithmetic,
  reader whose input `0` at the block's thread indices is `xs`, and starting storage): TorchLean's
  `runBlock` stores `xs (n - 1 - ℓ)` at the thread index of each lane `ℓ`, through
  `Program.runBlock_ok` and `Program.round_ok`.
* `copy_hw` (the same premises): that, and `CopyRuns`: every candidate in `Frag.Cands` of
  `sQ 1 (swap n) m` that PTX95 allows at an option, or that is SC-consistent, and every
  HSA-consistent candidate of `sQ 2 (swap n) m`, at every launch, embeds `swap n` with each
  barrier synchronizing (`Cand.BarSW`, fenced `Cand.HsaBarSync`), and at values `rv` and `wv` as
  in `par_value` whose writes carry the values TorchLean's stage writes (`CopyHw`), the read of
  the lane `i` in each round returns the value `runBlock` stores for the lane `i`; no candidate
  of `sQ 1` or `sQ 2` has a data race; and at the launch `ringL n` a candidate of each that every
  model allows exists (`s_lin_disj`), so the premises are met.
* `copy_insts`: both at `n = 2`, `m = 2`, block `0` and at `n = 4`, `m = 6`, block `3`, reading
  the thread index, with `runBlock`'s stores computed.
* B409 (a), every `n` and `m`: `copy_undef` (at `m < n` the lane `m` stages a write past the
  array of `m` slots, so `DisjointWrites` fails and `runBlock` is `undefined`, through
  `blk_round_undef` and `blk_runBlock_undef`, which hold for every block program) and
  `copy_not_inb` (at `m < n` the fragment program `sQ md (swap n) m` is not in bounds, so no
  candidate is in `Frag.Cands`).
* B409 (b), the values from the candidate's reads-from: `rfVal X wv init r ℓ` is the value `wv w ℓ`
  of the write `w` the event `r` reads `ℓ` from at the candidate `X`, `init ℓ` when it reads from
  none; `CopyVal` (the read of the lane `i` in each round reads from the mirrored lane's write of
  that round, and `runBlock`'s store for the lane `i` is `rfVal` at the inputs `xs` as the write
  values), by `copy_val` (`xv_rf`, `copy_vals`); `CopyAll` is `CopyVal` on every execution PTX95
  allows (every option), every SC-consistent one and every one the HSA model allows. Unlike
  `CopyHw`, no value assignment is a premise.
* `copy_all` (every `n`, `m`, block `b` with `(b + 1) * n < 2 ^ 64`, arithmetic, reader whose
  input `0` at the block's thread indices is `xs`, and storage): `runBlock` is
  `if n ≤ m then pure (the stores) else undefined`; at `n ≤ m`, `CopyRuns` and `CopyAll`
  (`copy_runs`); at `m < n`, no candidate of `sQ md (swap n) m` at any `md` and launch.
  `copy_hw` is its corollary at `n ≤ m`, statement unchanged.
* `copy_all_insts`: `CopyAll` at `n = 2`, `m = 2`, block `0` and at `n = 4`, `m = 6`, block `3`,
  and at `n = 4`, `m = 2`, block `1` (`m < n`) `runBlock` undefined and no candidate.
* The negative control. `s0_stale` (every round program `P` over bytes, `B` at
  which `sQ 0 P B` is in bounds, round `r`, worker `i` and read `j` of a byte the worker writes in
  no round up to `r`): `sQ 0 P B`, `sQ 1 P B` without its arrives and waits, has a numbering of
  its positions at which that load reads from no write, both in a candidate in `Frag.Cands` at
  `ringL P.workers` that PTX95 allows at every option (`linSep`) and in one that is HSA-consistent
  and SC-consistent (`linTr`); the value such a load returns is the program's initial byte, and
  the hardware control that states it against TorchLean's output, at Frag runs of the register
  copy, is GPUCoreTest/RoundsCtl.lean's `copy_stale`. The graph control, about
  the machine's graphs and not Frag runs: `copy_gstale` (every `n` at which no lane is its own
  mirror, reader, inputs `xs` and initial values `init` with `init (n - 1 - i) ≠ xs (n - 1 - i)`),
  the barrier-free graph of `swap n` with no reads-from has the laws and its read of the lane `i`
  returns `init (n - 1 - i)`, not what `runBlock` stores; round 196's `CopyStale`, `copy_stale`
  and `copy_controls` are `GCopyStale`, `gcopy_stale` and `gcopy_controls`, statements unchanged,
  each one line from `copy_gstale`.
  GPUCoreTest/RoundsFrag.lean's `word_stale` is a control at another fragment program.

What is modelled and what is not (B301 part (b)): the fragment and the round programs model the
memory steps (each staged write, each read of the shared array) and the barrier steps between
them. Frag has byte values and no arithmetic, so the value a write carries is not computed by the
fragment: `CopyHw` takes values `wv` at the write events, which must be what TorchLean's stage of
that lane writes in that round (`Stage.run`), and the theorem says each read returns them through
the reads-from of the candidate. TorchLean's expression and body evaluation (the input read, the
index arithmetic of the addresses, the final stores) stays on TorchLean's side
(`copy_runBlock`); the copy computes nothing on the values, so nothing of TorchLean's arithmetic
is needed or modelled. Since round 195 `CopyAll` makes the values from the candidate's reads-from
(`rfVal`), so its write values are the inputs and not a premise. Not proved here: launches of more
than one block at once (each block is its own CTA at `ringL n`). TorchLean's other block programs
with staged writes, the staged matrix product among them, are GPUCoreTest/RoundsStaged.lean's.
-/

@[expose] public section

namespace GPUCore.Par.Rounds.FragTest

open GPUCore GPUCore.Frag GPUCore.Frag.Test GPUCore.Frag.AMDTest PTX

/-! ## TorchLean's two-round shared copy -/

/-- **The two-round shared copy as a TorchLean block program** of `n` lanes and one shared array
of `m` slots: the state of a lane is one scalar, at the start the input `0` at its thread index;
in each of the two rounds the lane stages the input `0` at its thread index into the shared slot
`thread % n` of the array `0` (unmasked) and steps to the shared slot `(n - 1) - thread % n`
(operand `1`, the array `0` after the one input); at the end it stores its state at its thread
index (unmasked). -/
def copyB (α : Type) (n m : ℕ) : TorchLean.Kernel.Block.Program α where
  lanes := n
  inputs := 1
  shared := [m]
  rounds := 2
  state := 1
  init := .bind (.load 0 (.var .zero)) (.result fun _ => .zero)
  stage :=
    { writes := 1
      body := .bind (.load 0 (.var (.succ .zero))) (.result fun _ => .zero)
      array := fun _ => 0
      mask := fun _ => .predicate true
      address := fun _ => .indexBinary .mod (.var (.succ .zero)) (.index n.toUInt64) }
  step := .bind (.load 1 (.indexBinary .sub (.index (n - 1).toUInt64)
      (.indexBinary .mod (.var (TorchLean.Kernel.Var.skip 1 (.succ .zero))) (.index n.toUInt64))))
    (.result fun _ => .zero)
  slots := 1
  stateOf := fun _ => 0
  mask := fun _ => .predicate true
  address := fun _ => .var .zero

/-- The states of `copyB`'s lanes after `r` rounds, when the input `0` of the lane `ℓ` is `xs ℓ`:
`xs ℓ` before the first round, the mirrored lane's `xs (n - 1 - ℓ)` after each. -/
def copyS {α : Type} (xs : ℕ → α) (n : ℕ) : ℕ → ℕ → Fin 1 → α
  | 0, ℓ, _ => xs ℓ
  | _ + 1, ℓ, _ => xs (n - 1 - ℓ)

/-- The writes of a list of one write per index are the list of those writes (every `g`, `l`). -/
theorem copy_flatten {β γ : Type} (g : β → γ) (l : List β) :
    (l.map fun x => [g x]).flatten = l.map g := by
  induction l with
  | nil => rfl
  | cons x l ih => simp [ih]

/-- A successful TorchLean block result determines its value (every `a`, `b`). -/
theorem copy_pure_inj {β : Type} {a b : β}
    (h : (pure a : ExceptT TorchLean.Kernel.Error Option β) = pure b) : a = b := by
  have h' : (some (Except.ok a) : Option (Except TorchLean.Kernel.Error β)) = some (Except.ok b) :=
    congrArg ExceptT.run h
  exact Except.ok.inj (Option.some.inj h')

/-- **The index arithmetic of `copyB`** at the lane `ℓ < n` of the block `b`, `(b + 1) * n` below
`2 ^ 64`: the thread index modulo `n` is `ℓ`, `(n - 1) - ℓ` does not wrap, and `ℓ` and
`n - 1 - ℓ` convert to `UInt64` and back unchanged. -/
theorem copy_idx {n b ℓ : ℕ} (hℓ : ℓ < n) (h64 : (b + 1) * n < 2 ^ 64) :
    TorchLean.Kernel.Block.thread n b ℓ % n.toUInt64 = ℓ.toUInt64 ∧
      (n - 1 - ℓ).toUInt64 = (n - 1).toUInt64 - ℓ.toUInt64 ∧
      (n - 1 - ℓ).toUInt64.toNat = n - 1 - ℓ ∧ ℓ.toUInt64.toNat = ℓ := by
  rw [Nat.add_mul, Nat.one_mul] at h64
  have h1 : b * n + ℓ < 2 ^ 64 := Nat.lt_of_le_of_lt (Nat.add_le_add_left hℓ.le _) h64
  have h2 : n < 2 ^ 64 := Nat.lt_of_le_of_lt (Nat.le_add_left n (b * n)) h64
  refine ⟨?_, UInt64.ofNat_sub (by omega),
    TorchLean.Nat.toNat_toUInt64_of_lt (Nat.lt_of_le_of_lt (by omega) h2),
    TorchLean.Nat.toNat_toUInt64_of_lt (Nat.lt_trans hℓ h2)⟩
  show (b * n + ℓ).toUInt64 % n.toUInt64 = _
  rw [TorchLean.Nat.toUInt64_mod h1 h2, Nat.add_comm, Nat.add_mul_mod_self_right,
    Nat.mod_eq_of_lt hℓ]

/-- **The writes of a round of `copyB` are disjoint and inside the array** (every `n < 2 ^ 64`,
`m ≥ n` and values `xs`): the lane `ℓ` writes the slot `ℓ` of the array `0` of `m` slots. -/
theorem copy_disjoint {α : Type} {n m : ℕ} (hm : n ≤ m) (h2 : n < 2 ^ 64) (xs : ℕ → α) :
    TorchLean.Kernel.Block.DisjointWrites [m]
      (((List.range n).map fun ℓ => [((0 : ℕ), ℓ.toUInt64, xs ℓ)]).flatten) := by
  rw [copy_flatten (fun ℓ => ((0 : ℕ), ℓ.toUInt64, xs ℓ))]
  refine ⟨?_, fun w hw => ?_⟩
  · rw [List.map_map]
    refine List.Nodup.map_on (fun a ha c hc h => ?_) List.nodup_range
    simp only [Function.comp_apply, Prod.mk.injEq, true_and] at h
    exact TorchLean.Nat.toUInt64_inj (Nat.lt_trans (List.mem_range.1 ha) h2)
      (Nat.lt_trans (List.mem_range.1 hc) h2) h
  · obtain ⟨ℓ, hℓ, rfl⟩ := List.mem_map.1 hw
    have hℓ' := List.mem_range.1 hℓ
    refine ⟨m, rfl, ?_⟩
    show ℓ.toUInt64.toNat < m
    rw [TorchLean.Nat.toNat_toUInt64_of_lt (Nat.lt_trans hℓ' h2)]
    exact Nat.lt_of_lt_of_le hℓ' hm

section Run

variable {α : Type} (A : TorchLean.Kernel.Arithmetic α) (read : TorchLean.Kernel.Reader α)

/-- **What the lane `ℓ` of `copyB` stages in a round** (every `n`, `m`, block `b` with
`(b + 1) * n < 2 ^ 64`, lane `ℓ < n` and round `r`): when the input `0` at its thread index is
`x`, the one write `x` into the slot `ℓ` of the array `0`. -/
theorem copy_stage {n m b ℓ : ℕ} (hℓ : ℓ < n) (h64 : (b + 1) * n < 2 ^ 64) {x : α}
    (hx : read 0 (TorchLean.Kernel.Block.thread n b ℓ) = .ok x) (r : ℕ) :
    (copyB α n m).stage.run A read r.toUInt64 (TorchLean.Kernel.Block.thread n b ℓ) =
      .ok [(0, ℓ.toUInt64, x)] := by
  have hmod := (copy_idx hℓ h64).1
  have hb : (copyB α n m).stage.body.eval A read
      (TorchLean.Kernel.Env.stage r.toUInt64 (TorchLean.Kernel.Block.thread n b ℓ)) =
        .ok fun _ => x := by
    show (read 0 (TorchLean.Kernel.Block.thread n b ℓ) >>= fun v =>
      (.ok fun _ => v : Except TorchLean.Kernel.Error (Fin 1 → α))) = _
    rw [hx]
    rfl
  have he : TorchLean.Kernel.Thread.evalMasked A read
      (TorchLean.Kernel.Env.stage r.toUInt64 (TorchLean.Kernel.Block.thread n b ℓ))
      (copyB α n m).stage.mask (copyB α n m).stage.address
      (List.finRange (copyB α n m).stage.writes) = .ok [(true, ℓ.toUInt64, ⟨0, Nat.one_pos⟩)] :=
    TorchLean.Kernel.Thread.evalMasked_ok A read
      (TorchLean.Kernel.Env.stage r.toUInt64 (TorchLean.Kernel.Block.thread n b ℓ))
      (copyB α n m).stage.mask (copyB α n m).stage.address
      (List.finRange (copyB α n m).stage.writes) (fun _ => true) (fun _ => ℓ.toUInt64)
      (fun _ _ => rfl) (fun _ _ => by
        show Except.ok (TorchLean.Kernel.Block.thread n b ℓ % n.toUInt64) = _
        rw [hmod])
  simp only [TorchLean.Kernel.Block.Stage.run, hb, he]
  rfl

/-- **The step of the lane `ℓ` of `copyB`** (every `n`, `m ≥ n`, block `b` with
`(b + 1) * n < 2 ^ 64`, lane `ℓ < n`, values `xs`, storage, state and round): after the round's
writes, the lane `ℓ'` writing `xs ℓ'` into the slot `ℓ'`, the step reads the slot `n - 1 - ℓ`
and its state is `xs (n - 1 - ℓ)`. -/
theorem copy_step {n m b ℓ : ℕ} (hm : n ≤ m) (h64 : (b + 1) * n < 2 ^ 64) (hℓ : ℓ < n)
    (xs : ℕ → α) (shared : TorchLean.Kernel.Block.Shared α) (s : Fin 1 → α) (r : ℕ) :
    (copyB α n m).step.eval A (TorchLean.Kernel.Block.reader read 1 [m]
      (TorchLean.Kernel.Block.apply shared
        (((List.range n).map fun ℓ => [((0 : ℕ), ℓ.toUInt64, xs ℓ)]).flatten)))
      (TorchLean.Kernel.Env.slots (t := .scalar) 1 s
        (TorchLean.Kernel.Env.stage r.toUInt64 (TorchLean.Kernel.Block.thread n b ℓ))) =
      .ok fun _ => xs (n - 1 - ℓ) := by
  obtain ⟨hmod, hsub, hnat, -⟩ := copy_idx hℓ h64
  have h2 : n < 2 ^ 64 := Nat.lt_of_le_of_lt (Nat.le_mul_of_pos_left n (Nat.succ_pos b)) h64
  have hj : n - 1 - ℓ < n := by omega
  have hr : TorchLean.Kernel.Block.reader read 1 [m]
      (TorchLean.Kernel.Block.apply shared
        (((List.range n).map fun ℓ => [((0 : ℕ), ℓ.toUInt64, xs ℓ)]).flatten)) 1
      ((n - 1).toUInt64 - TorchLean.Kernel.Block.thread n b ℓ % n.toUInt64) =
        .ok (xs (n - 1 - ℓ)) := by
    rw [hmod, ← hsub]
    unfold TorchLean.Kernel.Block.reader
    show (if ((n - 1 - ℓ).toUInt64).toNat < m then Except.ok (TorchLean.Kernel.Block.apply shared
        (((List.range n).map fun ℓ => [((0 : ℕ), ℓ.toUInt64, xs ℓ)]).flatten) 0
          (n - 1 - ℓ).toUInt64)
      else .error (TorchLean.Kernel.Error.bounds 1 (n - 1 - ℓ).toUInt64 m)) = _
    simp only [hnat, show n - 1 - ℓ < m by omega, ↓reduceIte]
    refine congrArg Except.ok (TorchLean.Kernel.Block.apply_get (copy_disjoint hm h2 xs).1 shared
      (w := ((0 : ℕ), (n - 1 - ℓ).toUInt64, xs (n - 1 - ℓ))) ?_)
    rw [copy_flatten (fun ℓ => ((0 : ℕ), ℓ.toUInt64, xs ℓ))]
    exact List.mem_map.2 ⟨n - 1 - ℓ, List.mem_range.2 hj, rfl⟩
  show (TorchLean.Kernel.Block.reader read 1 [m]
      (TorchLean.Kernel.Block.apply shared
        (((List.range n).map fun ℓ => [((0 : ℕ), ℓ.toUInt64, xs ℓ)]).flatten)) 1
      ((n - 1).toUInt64 - TorchLean.Kernel.Block.thread n b ℓ % n.toUInt64) >>= fun v =>
        (.ok fun _ => v : Except TorchLean.Kernel.Error (Fin 1 → α))) = _
  rw [hr]
  rfl

/-- **The stores of a lane of `copyB`** (every `n`, `m`, thread index `t` and state `s`): its one
store, `s 0` at `t`. -/
theorem copy_stores {n m : ℕ} (t : UInt64) (s : Fin 1 → α) :
    (copyB α n m).stores A read t s = .ok [(t, s 0)] := by
  unfold TorchLean.Kernel.Block.Program.stores
  rw [TorchLean.Kernel.Thread.evalMasked_ok A read _ _ _ _ (fun _ => true) (fun _ => t)
    (fun _ _ => rfl) (fun _ _ => rfl)]
  rfl

/-- **TorchLean's semantics of the two-round shared copy** (every `n`, `m ≥ n`, block `b` with
`(b + 1) * n < 2 ^ 64`, arithmetic `A`, reader whose input `0` at the thread index of each lane
`ℓ < n` of the block is `xs ℓ`, and starting storage `junk`): `runBlock` stores, lane by lane,
`xs (n - 1 - ℓ)` at the thread index of the lane `ℓ` (`Program.runBlock_ok`, each round by
`Program.round_ok`). -/
theorem copy_runBlock {n m b : ℕ} (hm : n ≤ m) (h64 : (b + 1) * n < 2 ^ 64) (xs : ℕ → α)
    (hx : ∀ ℓ < n, read 0 (TorchLean.Kernel.Block.thread n b ℓ) = .ok (xs ℓ))
    (junk : TorchLean.Kernel.Block.Shared α) :
    (copyB α n m).runBlock A read b junk =
      pure (((List.range n).map fun ℓ =>
        [(TorchLean.Kernel.Block.thread n b ℓ, xs (n - 1 - ℓ))]).flatten) := by
  have h2 : n < 2 ^ 64 := Nat.lt_of_le_of_lt (Nat.le_mul_of_pos_left n (Nat.succ_pos b)) h64
  refine TorchLean.Kernel.Block.Program.runBlock_ok A read (copyB α n m) b (copyS xs n)
    (fun ℓ hℓ => ?_) (fun r _ shared => ⟨_, TorchLean.Kernel.Block.Program.round_ok A read
      (copyB α n m) b r shared (copyS xs n r) (copyS xs n (r + 1))
      (fun ℓ => [((0 : ℕ), ℓ.toUInt64, xs ℓ)]) (fun ℓ hℓ => copy_stage A read hℓ h64 (hx ℓ hℓ) r)
      (copy_disjoint hm h2 xs) (fun ℓ hℓ => copy_step A read hm h64 hℓ xs shared _ r)⟩)
    (fun ℓ => [(TorchLean.Kernel.Block.thread n b ℓ, xs (n - 1 - ℓ))])
    (fun ℓ _ => copy_stores A read _ _) junk
  show (read 0 (TorchLean.Kernel.Block.thread n b ℓ) >>= fun v =>
    (.ok fun _ => v : Except TorchLean.Kernel.Error (Fin 1 → α))) = _
  rw [hx ℓ hℓ]
  rfl

/-- **A round whose writes are not disjoint inside their arrays is undefined** (every program
`p`, block, round `r`, storage and states, and lane writes `W`): when every lane's stage writes
`W ℓ` and those writes fail `DisjointWrites`, `Program.round` is `undefined` (B409). -/
theorem blk_round_undef (p : TorchLean.Kernel.Block.Program α) (block r : ℕ)
    (now : TorchLean.Kernel.Block.Shared α × List (Fin p.state → α))
    (W : ℕ → List (TorchLean.Kernel.Block.Write α))
    (hW : ∀ ℓ < p.lanes,
      p.stage.run A read r.toUInt64 (TorchLean.Kernel.Block.thread p.lanes block ℓ) = .ok (W ℓ))
    (hd : ¬ TorchLean.Kernel.Block.DisjointWrites p.shared ((List.range p.lanes).map W).flatten) :
    p.round A read block r now = TorchLean.Kernel.Block.undefined := by
  unfold TorchLean.Kernel.Block.Program.round
  rw [TorchLean.List.mapM_eq_pure (m := Except TorchLean.Kernel.Error) _ W _
    fun ℓ hℓ => hW ℓ (List.mem_range.mp hℓ), TorchLean.Kernel.Block.defined_ok_bind]
  simp only [hd, ↓reduceIte]

/-- **A block whose first round is undefined is undefined** (every program `p` with a round,
block and starting storage): when every lane's initial state is defined (`S ℓ`) and the round `0`
is `undefined` from every storage and states, `Program.runBlock` is `undefined` (B409). -/
theorem blk_runBlock_undef (p : TorchLean.Kernel.Block.Program α) (block : ℕ)
    (junk : TorchLean.Kernel.Block.Shared α) (S : ℕ → Fin p.state → α)
    (hS : ∀ ℓ < p.lanes, p.init.eval A read
      (TorchLean.Kernel.Env.output (TorchLean.Kernel.Block.thread p.lanes block ℓ)) = .ok (S ℓ))
    (hp : 0 < p.rounds)
    (hr : ∀ now, p.round A read block 0 now = TorchLean.Kernel.Block.undefined) :
    p.runBlock A read block junk = TorchLean.Kernel.Block.undefined := by
  unfold TorchLean.Kernel.Block.Program.runBlock
  rw [TorchLean.List.mapM_eq_pure (m := Except TorchLean.Kernel.Error) _ S _
    fun ℓ hℓ => hS ℓ (List.mem_range.mp hℓ), TorchLean.Kernel.Block.defined_ok_bind]
  obtain ⟨k, hk⟩ := Nat.exists_eq_add_one_of_ne_zero hp.ne'
  simp only [hk, List.range_succ_eq_map, List.foldlM_cons, hr]
  rfl

/-- **The copy into fewer slots than lanes is undefined** (B409 (a); every `n`, `m < n`, block
`b` with `(b + 1) * n < 2 ^ 64`, arithmetic, reader whose input `0` at the block's thread indices
is `xs`, and starting storage): the lane `m` stages a write into the slot `m` of the array of `m`
slots, so the writes of the round `0` are not inside the array (`DisjointWrites` fails) and
`runBlock` is `undefined`. -/
theorem copy_undef {n m b : ℕ} (hm : m < n) (h64 : (b + 1) * n < 2 ^ 64) (xs : ℕ → α)
    (hx : ∀ ℓ < n, read 0 (TorchLean.Kernel.Block.thread n b ℓ) = .ok (xs ℓ))
    (junk : TorchLean.Kernel.Block.Shared α) :
    (copyB α n m).runBlock A read b junk = TorchLean.Kernel.Block.undefined := by
  have h2 : n < 2 ^ 64 := Nat.lt_of_le_of_lt (Nat.le_mul_of_pos_left n (Nat.succ_pos b)) h64
  have hnd : ¬ TorchLean.Kernel.Block.DisjointWrites [m]
      (((List.range n).map fun ℓ => [((0 : ℕ), ℓ.toUInt64, xs ℓ)]).flatten) := by
    intro hd
    obtain ⟨k, hk, hlt⟩ := hd.2 ((0 : ℕ), m.toUInt64, xs m) (by
      rw [copy_flatten (fun ℓ => ((0 : ℕ), ℓ.toUInt64, xs ℓ))]
      exact List.mem_map.2 ⟨m, List.mem_range.2 hm, rfl⟩)
    dsimp only at hk hlt
    simp only [List.getElem?_cons_zero, Option.some.injEq] at hk
    subst hk
    rw [TorchLean.Nat.toNat_toUInt64_of_lt (Nat.lt_trans hm h2)] at hlt
    exact Nat.lt_irrefl _ hlt
  refine blk_runBlock_undef A read (copyB α n m) b junk (copyS xs n 0) (fun ℓ hℓ => ?_)
    Nat.two_pos fun now => blk_round_undef A read (copyB α n m) b 0 now
      (fun ℓ => [((0 : ℕ), ℓ.toUInt64, xs ℓ)]) (fun ℓ hℓ => copy_stage A read hℓ h64 (hx ℓ hℓ) 0)
      hnd
  show (read 0 (TorchLean.Kernel.Block.thread n b ℓ) >>= fun v =>
    (.ok fun _ => v : Except TorchLean.Kernel.Error (Fin 1 → α))) = _
  rw [hx ℓ hℓ]
  rfl

end Run

/-! ## The copy on every execution the contracts allow -/

/-- **A candidate's reads of the copy give `runBlock`'s values** (at the map `f` of the events of
`swap n` into the candidate `X`): at values `rv` and `wv` as in `par_value` (a read that reads
from a write returns the write's value, one that reads from none the initial `init`) whose image
of each write of `swap n` carries what TorchLean's stage of that lane writes in that round
(`Stage.run` of `copyB` at the lane's thread index in the block `b`), whenever `runBlock` of
`copyB α n m` at the block `b` from `junk` stores `out`, the entry `i` of `out` is the thread
index of the lane `i` with the value the image of the read of the lane `i` returns, in each of
the two rounds. -/
def CopyHw {α : Type} (n m b : ℕ) (A : TorchLean.Kernel.Arithmetic α)
    (read : TorchLean.Kernel.Reader α) (junk : TorchLean.Kernel.Block.Shared α) (X : PTX.Cand)
    (f : (Par.Rounds.Test.swap n).Ev → X.E) : Prop :=
  ∀ (rv wv : X.E → ℕ → α) (init : ℕ → α),
    (∀ w r ℓ, X.rf w r ℓ → rv r ℓ = wv w ℓ) →
    (∀ r ℓ, (X.lab r).IsRead ∧ (X.lab r).Byte ℓ → (∀ w, ¬ X.rf w r ℓ) → rv r ℓ = init ℓ) →
    (∀ x ℓ, (Par.Rounds.Test.swap n).wloc x = some ℓ →
      (copyB α n m).stage.run A read (x.1 : ℕ).toUInt64
        (TorchLean.Kernel.Block.thread n b x.2.1) = .ok [(0, ℓ.toUInt64, wv (f x) ℓ)]) →
    ∀ out, (copyB α n m).runBlock A read b junk = pure out →
      ∀ (r : Fin 2) (i : Fin n), out[(i : ℕ)]? =
        some (TorchLean.Kernel.Block.thread n b i, rv (f (Par.Rounds.Test.rdEv n r i)) (n - 1 - i))

/-- **The round value gives `CopyHw`** (every `n`, `m ≥ n`, block `b` with
`(b + 1) * n < 2 ^ 64`, arithmetic, reader whose input `0` at the block's thread indices is `xs`,
storage, candidate `X`, map `f` and synchronization `s`): at the read of the lane `i` in the
round `r`, `XValue` gives the value of the mirrored lane's write of the round `r` (the latest
write of the location `n - 1 - i` up to the round `r`); that write carries `xs (n - 1 - i)`
(`copy_stage`), which `runBlock` stores for the lane `i` (`copy_runBlock`). -/
theorem copy_read {α : Type} (A : TorchLean.Kernel.Arithmetic α)
    (read : TorchLean.Kernel.Reader α) {n m b : ℕ} (hm : n ≤ m) (h64 : (b + 1) * n < 2 ^ 64)
    {xs : ℕ → α} (hx : ∀ ℓ < n, read 0 (TorchLean.Kernel.Block.thread n b ℓ) = .ok (xs ℓ))
    (junk : TorchLean.Kernel.Block.Shared α) {X : PTX.Cand}
    {f : (Par.Rounds.Test.swap n).Ev → X.E} {s : X.E → X.E → Prop} (h : XValue X f s) :
    CopyHw n m b A read junk X f := by
  intro rv wv init hv hi hw out hout r i
  have hi' : (i : ℕ) < n := i.2
  have hj : n - 1 - (i : ℕ) < n := by omega
  have h1 : rv (f (Par.Rounds.Test.rdEv n r i)) (n - 1 - i) =
      wv (f (Par.Rounds.Test.wrEv n r ⟨n - 1 - i, hj⟩)) (n - 1 - i) :=
    (h α rv wv init hv hi (Par.Rounds.Test.rdEv n r i) (n - 1 - i) rfl).2.1
      (Par.Rounds.Test.wrEv n r ⟨n - 1 - i, hj⟩) rfl le_rfl fun _ _ h => h
  have h2 := (copy_stage A read (m := m) hj h64 (hx _ hj) r).symm.trans
    (hw (Par.Rounds.Test.wrEv n r ⟨n - 1 - i, hj⟩) (n - 1 - i) rfl)
  have h3 : xs (n - 1 - i) = wv (f (Par.Rounds.Test.wrEv n r ⟨n - 1 - i, hj⟩)) (n - 1 - i) :=
    congrArg (fun w => w.2.2) (List.cons.inj (Except.ok.inj h2)).1
  rw [← copy_pure_inj ((copy_runBlock A read hm h64 xs hx junk).symm.trans hout),
    copy_flatten (fun ℓ => (TorchLean.Kernel.Block.thread n b ℓ, xs (n - 1 - ℓ))),
    List.getElem?_map, List.getElem?_range hi', h1, ← h3]
  rfl

/-- **The copy at the contracts** (`n` lanes, `m` slots, block `b`, arithmetic `A`, reader `read`,
storage `junk`): every candidate in `Frag.Cands` of `sQ 1 (swap n) m` at every launch that PTX95
allows at an option `o`, or that is SC-consistent, embeds `swap n` by some `f` with each barrier
of `swap n` a `Cand.BarSW` edge and `CopyHw` at `f`; every HSA-consistent candidate of
`sQ 2 (swap n) m` likewise with each barrier a `Cand.HsaBarSync` edge; no candidate of
`sQ 1 (swap n) m` or `sQ 2 (swap n) m` has a data race; and for `md` 1 and 2 a candidate of
`sQ md (swap n) m` at the launch `ringL n` that is SC-consistent, HSA-consistent and allowed by
PTX95 at every option embeds `swap n`. -/
def CopyRuns {α : Type} (n m b : ℕ) (A : TorchLean.Kernel.Arithmetic α)
    (read : TorchLean.Kernel.Reader α) (junk : TorchLean.Kernel.Block.Shared α) : Prop :=
  (∀ L X, Cands (sQ 1 (Par.Rounds.Test.swap n) m) L X → ∀ o, X.Allowed o →
    ∃ f, CandEmbeds (Par.Rounds.Test.swap n) X f ∧
      (∀ x y, (Par.Rounds.Test.swap n).Bar x y → X.BarSW (f x) (f y)) ∧
      CopyHw n m b A read junk X f) ∧
  (∀ L X, Cands (sQ 1 (Par.Rounds.Test.swap n) m) L X → X.SCConsistent →
    ∃ f, CandEmbeds (Par.Rounds.Test.swap n) X f ∧
      (∀ x y, (Par.Rounds.Test.swap n).Bar x y → X.BarSW (f x) (f y)) ∧
      CopyHw n m b A read junk X f) ∧
  (∀ L X, Cands (sQ 2 (Par.Rounds.Test.swap n) m) L X → X.AMDConsistent →
    ∃ f, CandEmbeds (Par.Rounds.Test.swap n) X f ∧
      (∀ x y, (Par.Rounds.Test.swap n).Bar x y → X.HsaBarSync (f x) (f y)) ∧
      CopyHw n m b A read junk X f) ∧
  (∀ md, (md = 1 ∨ md = 2) → ∀ L X, Cands (sQ md (Par.Rounds.Test.swap n) m) L X →
    ∀ fp cs, ¬ X.DataRace fp cs) ∧
  ∀ md, (md = 1 ∨ md = 2) → ∃ X : PTX.Cand, Cands (sQ md (Par.Rounds.Test.swap n) m) (ringL n) X ∧
    X.SCConsistent ∧ X.AMDConsistent ∧ (∀ o, X.Allowed o) ∧
    ∃ f, CandEmbeds (Par.Rounds.Test.swap n) X f

/-! ## The values from the candidate's reads-from (B409 (b)) -/

/-- **The value a read of a candidate returns at its reads-from** (every candidate `X`, write
values `wv`, initial values `init`, event `r` and byte `ℓ`): the value `wv w ℓ` of the write `w`
that `r` reads the byte `ℓ` from, when there is one, and `init ℓ` otherwise. Labels carry no
values, so this is how values at a candidate are made from its reads-from. -/
noncomputable def rfVal {V : Type} (X : PTX.Cand) (wv : X.E → ℕ → V) (init : ℕ → V) (r : X.E)
    (ℓ : ℕ) : V :=
  open Classical in if h : ∃ w, X.rf w r ℓ then wv h.choose ℓ else init ℓ

/-- **`rfVal` at a read that reads from a write** (every candidate with at most one source per
byte): the write's value. -/
theorem rfVal_rf {V : Type} {X : PTX.Cand} {wv : X.E → ℕ → V} {init : ℕ → V}
    (hu : ∀ w w' e ℓ, X.rf w e ℓ → X.rf w' e ℓ → w = w') {w r : X.E} {ℓ : ℕ}
    (hw : X.rf w r ℓ) : rfVal X wv init r ℓ = wv w ℓ := by
  have he : ∃ w, X.rf w r ℓ := ⟨w, hw⟩
  unfold rfVal
  rw [dite_eq_left he]
  exact congrArg (wv · ℓ) (hu _ _ _ _ he.choose_spec hw)

/-- **`rfVal` at a read that reads from no write**: the initial value. -/
theorem rfVal_none {V : Type} {X : PTX.Cand} {wv : X.E → ℕ → V} {init : ℕ → V} {r : X.E}
    {ℓ : ℕ} (hn : ∀ w, ¬ X.rf w r ℓ) : rfVal X wv init r ℓ = init ℓ := by
  unfold rfVal
  rw [dite_eq_right (show ¬ ∃ w, X.rf w r ℓ from fun ⟨w, hw⟩ => hn w hw)]

/-- A candidate in `Frag.Cands` has at most one source per byte of a read (every program, launch
and candidate). -/
theorem cands_rf_uniq {P : Litmus} {L : Launch} {X : PTX.Cand} (h : Cands P L X) :
    ∀ w w' e ℓ, X.rf w e ℓ → X.rf w' e ℓ → w = w' := by
  obtain ⟨-, -, -, -, -, -, hu, -⟩ := h
  exact hu

/-- **The round value as reads-from** (every round program `R` over bytes, candidate `X` with at
most one source per byte, map `f` and synchronization `s` with `XValue`, and read `y` of `ℓ`):
the image of `y` reads `ℓ` from the image of the write of `ℓ` in the latest round up to `y`'s that
writes it, and from no write when no round up to `y`'s writes it: `XValue` at the values
`rfVal X (fun w _ => some w) (fun _ => none)`, `some w` at the write `w` and `none` at the
start. -/
theorem xv_rf {R : Rounds ℕ} {X : PTX.Cand} {f : R.Ev → X.E} {s : X.E → X.E → Prop}
    (h : XValue X f s) (hu : ∀ w w' e ℓ, X.rf w e ℓ → X.rf w' e ℓ → w = w') {y : R.Ev}
    {ℓ : ℕ} (hy : R.rloc y = some ℓ) :
    (∀ x, R.wloc x = some ℓ → (x.1 : ℕ) ≤ y.1 →
      (∀ x', R.wloc x' = some ℓ → (x'.1 : ℕ) ≤ y.1 → (x'.1 : ℕ) ≤ x.1) → X.rf (f x) (f y) ℓ) ∧
    ((∀ x, R.wloc x = some ℓ → (y.1 : ℕ) < x.1) → ∀ w, ¬ X.rf w (f y) ℓ) := by
  have hv := (h (Option X.E) (rfVal X (fun w _ => some w) fun _ => none) (fun w _ => some w)
    (fun _ => none) (fun _ _ _ hw => rfVal_rf hu hw) (fun _ _ _ hn => rfVal_none hn) y ℓ hy).2
  refine ⟨fun x hx hle hmax => ?_, fun hlt w hw => ?_⟩
  · have h1 := hv.1 x hx hle hmax
    by_cases he : ∃ w, X.rf w (f y) ℓ
    · obtain ⟨w, hw⟩ := he
      rw [rfVal_rf hu hw] at h1
      rw [← Option.some.inj h1]
      exact hw
    · rw [rfVal_none fun w hw => he ⟨w, hw⟩] at h1
      exact absurd h1 (by simp)
  · have h2 := hv.2 hlt
    rw [rfVal_rf hu hw] at h2
    exact absurd h2 (by simp)

/-- A write of `swap n` of the location `ℓ` is the worker `ℓ`'s. -/
theorem swap_wloc {n : ℕ} {x : (Par.Rounds.Test.swap n).Ev} {ℓ : ℕ}
    (hx : (Par.Rounds.Test.swap n).wloc x = some ℓ) : ℓ = x.2.1 := by
  rcases x with ⟨r', i', j | _ | _ | _ | _ | _⟩ <;> simp [wloc] at hx
  simp [Par.Rounds.Test.swap] at hx
  exact hx.symm

/-- **The values of the copy at every candidate meet `CopyHw`'s premises** (B409 (b); every `n`,
`m`, `md`, block `b` with `(b + 1) * n < 2 ^ 64`, arithmetic, reader whose input `0` at the block's
thread indices is `xs`, storage `junk`, launch, candidate `X` in `Frag.Cands` of
`sQ md (swap n) m` and map `f`): at the read values `rfVal X wv init`, the write values
`wv _ ℓ = xs ℓ` (the value TorchLean's stage writes into the slot `ℓ`, in each round, the lane `ℓ`
being the one that writes it) and the initial values `init ℓ = junk 0 ℓ` (the starting storage),
a read that reads from a write returns its value, one that reads from none the initial value,
and the image of each write of `swap n` carries what TorchLean's stage writes. -/
theorem copy_vals {α : Type} (A : TorchLean.Kernel.Arithmetic α)
    (read : TorchLean.Kernel.Reader α) {n m b md : ℕ} (h64 : (b + 1) * n < 2 ^ 64) {xs : ℕ → α}
    (hx : ∀ ℓ < n, read 0 (TorchLean.Kernel.Block.thread n b ℓ) = .ok (xs ℓ))
    (junk : TorchLean.Kernel.Block.Shared α) {L : Launch} {X : PTX.Cand}
    (hC : Cands (sQ md (Par.Rounds.Test.swap n) m) L X) (f : (Par.Rounds.Test.swap n).Ev → X.E) :
    (∀ w r ℓ, X.rf w r ℓ →
      rfVal X (fun _ ℓ => xs ℓ) (fun ℓ => junk 0 ℓ.toUInt64) r ℓ = xs ℓ) ∧
    (∀ r ℓ, (X.lab r).IsRead ∧ (X.lab r).Byte ℓ → (∀ w, ¬ X.rf w r ℓ) →
      rfVal X (fun _ ℓ => xs ℓ) (fun ℓ => junk 0 ℓ.toUInt64) r ℓ = junk 0 ℓ.toUInt64) ∧
    (∀ x ℓ, (Par.Rounds.Test.swap n).wloc x = some ℓ →
      (copyB α n m).stage.run A read (x.1 : ℕ).toUInt64
        (TorchLean.Kernel.Block.thread n b x.2.1) =
          .ok [(0, ℓ.toUInt64, (fun (_ : X.E) ℓ => xs ℓ) (f x) ℓ)]) := by
  refine ⟨fun _ _ _ hw => rfVal_rf (cands_rf_uniq hC) hw, fun _ _ _ hn => rfVal_none hn,
    fun x ℓ hxl => ?_⟩
  have hℓ := swap_wloc hxl
  subst hℓ
  exact copy_stage A read x.2.1.2 h64 (hx _ x.2.1.2) _

/-- **The copy's reads at a candidate's own values** (`n` lanes, `m` slots, block `b`, arithmetic
`A`, reader `read`, storage `junk`, inputs `xs`, candidate `X` and map `f`): whenever `runBlock`
stores `out`, in each round `r` the image of the read of the lane `i` reads the byte `n - 1 - i`
from the image of the write of the lane `n - 1 - i` in the round `r`, and the entry `i` of `out`
is the thread index of the lane `i` with the value `rfVal` gives that read (the write values
`xs`, the initial values the storage `junk`). -/
def CopyVal {α : Type} (n m b : ℕ) (A : TorchLean.Kernel.Arithmetic α)
    (read : TorchLean.Kernel.Reader α) (junk : TorchLean.Kernel.Block.Shared α) (xs : ℕ → α)
    (X : PTX.Cand) (f : (Par.Rounds.Test.swap n).Ev → X.E) : Prop :=
  ∀ out, (copyB α n m).runBlock A read b junk = pure out → ∀ (r : Fin 2) (i : Fin n),
    X.rf (f (Par.Rounds.Test.wrEv n r ⟨n - 1 - i, by have := i.2; omega⟩))
      (f (Par.Rounds.Test.rdEv n r i)) (n - 1 - i) ∧
    out[(i : ℕ)]? = some (TorchLean.Kernel.Block.thread n b i,
      rfVal X (fun _ ℓ => xs ℓ) (fun ℓ => junk 0 ℓ.toUInt64) (f (Par.Rounds.Test.rdEv n r i))
        (n - 1 - i))

/-- **The round value gives `CopyVal`** (every `n`, `m ≥ n`, block `b` with
`(b + 1) * n < 2 ^ 64`, arithmetic, reader whose input `0` at the block's thread indices is `xs`,
storage, candidate `X` in `Frag.Cands` of `sQ md (swap n) m`, map `f` and synchronization `s` with
`XValue`): the reads-from by `xv_rf`, the stored values by `copy_read` at `copy_vals`' values. -/
theorem copy_val {α : Type} (A : TorchLean.Kernel.Arithmetic α)
    (read : TorchLean.Kernel.Reader α) {n m b md : ℕ} (hm : n ≤ m) (h64 : (b + 1) * n < 2 ^ 64)
    {xs : ℕ → α} (hx : ∀ ℓ < n, read 0 (TorchLean.Kernel.Block.thread n b ℓ) = .ok (xs ℓ))
    (junk : TorchLean.Kernel.Block.Shared α) {L : Launch} {X : PTX.Cand}
    (hC : Cands (sQ md (Par.Rounds.Test.swap n) m) L X)
    {f : (Par.Rounds.Test.swap n).Ev → X.E} {s : X.E → X.E → Prop} (h : XValue X f s) :
    CopyVal n m b A read junk xs X f := by
  intro out hout r i
  have hi' : (i : ℕ) < n := i.2
  have hj : n - 1 - (i : ℕ) < n := by omega
  obtain ⟨h1, h2, h3⟩ := copy_vals A read h64 hx junk hC f
  exact ⟨(xv_rf h (cands_rf_uniq hC) (y := Par.Rounds.Test.rdEv n r i) (ℓ := n - 1 - i) rfl).1
      (Par.Rounds.Test.wrEv n r ⟨n - 1 - i, hj⟩) rfl le_rfl fun _ _ h => h,
    copy_read A read hm h64 hx junk h _ (fun _ ℓ => xs ℓ) _ h1 h2 h3 out hout r i⟩

/-- **The copy at the contracts at the candidate's own values** (`n` lanes, `m` slots, block `b`,
arithmetic `A`, reader `read`, storage `junk`, inputs `xs`): every candidate in `Frag.Cands` of
`sQ 1 (swap n) m` at every launch that PTX95 allows at an option `o`, or that is SC-consistent,
embeds `swap n` by some `f` with each barrier of `swap n` a `Cand.BarSW` edge and `CopyVal` at
`f`; every HSA-consistent candidate of `sQ 2 (swap n) m` likewise with each barrier a
`Cand.HsaBarSync` edge. -/
def CopyAll {α : Type} (n m b : ℕ) (A : TorchLean.Kernel.Arithmetic α)
    (read : TorchLean.Kernel.Reader α) (junk : TorchLean.Kernel.Block.Shared α) (xs : ℕ → α) :
    Prop :=
  (∀ L X, Cands (sQ 1 (Par.Rounds.Test.swap n) m) L X → ∀ o, X.Allowed o →
    ∃ f, CandEmbeds (Par.Rounds.Test.swap n) X f ∧
      (∀ x y, (Par.Rounds.Test.swap n).Bar x y → X.BarSW (f x) (f y)) ∧
      CopyVal n m b A read junk xs X f) ∧
  (∀ L X, Cands (sQ 1 (Par.Rounds.Test.swap n) m) L X → X.SCConsistent →
    ∃ f, CandEmbeds (Par.Rounds.Test.swap n) X f ∧
      (∀ x y, (Par.Rounds.Test.swap n).Bar x y → X.BarSW (f x) (f y)) ∧
      CopyVal n m b A read junk xs X f) ∧
  (∀ L X, Cands (sQ 2 (Par.Rounds.Test.swap n) m) L X → X.AMDConsistent →
    ∃ f, CandEmbeds (Par.Rounds.Test.swap n) X f ∧
      (∀ x y, (Par.Rounds.Test.swap n).Bar x y → X.HsaBarSync (f x) (f y)) ∧
      CopyVal n m b A read junk xs X f)

/-- **The copy's fragment program into fewer bytes than lanes is not in bounds** (B409 (a);
every `md`, `n` and `m < n`): the worker `m` stores one byte at the byte `m`, past the `m`
bytes. -/
theorem copy_not_inb {md n m : ℕ} (hm : m < n) :
    ¬ (sQ md (Par.Rounds.Test.swap n) m).InBounds := by
  intro h
  have ht : ((List.range 2).flatMap (vb md (fun _ _ => 1)
      (fun r i => ((Par.Rounds.Test.swap n).writes r i).length)
      (fun r i => ((Par.Rounds.Test.swap n).reads r i).length)
      (fun r i j => ((Par.Rounds.Test.swap n).writes r i).getD j 0)
      (fun r i j => ((Par.Rounds.Test.swap n).reads r i).getD j 0) m)) ∈
      (sQ md (Par.Rounds.Test.swap n) m).threads := List.mem_map.2 ⟨m, List.mem_range.2 hm, rfl⟩
  have h0 := h _ ht _ (List.mem_flatMap.2 ⟨0, List.mem_range.2 Nat.two_pos, List.mem_of_getElem?
    (mblk_st_at (md := md) (z := 1) (p := 1) (q := 1) (d := 0)
      (a := fun j => ((Par.Rounds.Test.swap n).writes 0 m).getD j 0)
      (b := fun j => ((Par.Rounds.Test.swap n).reads 0 m).getD j 0) Nat.one_pos)⟩)
  simp [Litmus.InBoundsInstr, mst, vQ, Par.Rounds.Test.swap] at h0

/-- **The copy at `n ≤ m` on every execution the contracts allow** (every `n`, `m ≥ n`, block `b`
with `(b + 1) * n < 2 ^ 64`, arithmetic, reader whose input `0` at the block's thread indices is
`xs`, and storage): `CopyRuns` and `CopyAll`, by `v_self_all` at `swap n`, `copy_read`,
`copy_val` and `s_lin_disj`. -/
theorem copy_runs {α : Type} (A : TorchLean.Kernel.Arithmetic α)
    (read : TorchLean.Kernel.Reader α) {n m b : ℕ} (hm : n ≤ m) (h64 : (b + 1) * n < 2 ^ 64)
    {xs : ℕ → α} (hx : ∀ ℓ < n, read 0 (TorchLean.Kernel.Block.thread n b ℓ) = .ok (xs ℓ))
    (junk : TorchLean.Kernel.Block.Shared α) :
    CopyRuns n m b A read junk ∧ CopyAll n m b A read junk xs := by
  have hD : (Par.Rounds.Test.swap n).DisjointWrites := fun r _ => by
    show ((List.range n).flatMap fun i => [i]).Nodup
    rw [List.flatMap_singleton']
    exact List.nodup_range
  have hB : ∀ r < (Par.Rounds.Test.swap n).rounds, ∀ i < (Par.Rounds.Test.swap n).workers,
      (∀ ℓ ∈ (Par.Rounds.Test.swap n).writes r i, ℓ < m) ∧
        ∀ ℓ ∈ (Par.Rounds.Test.swap n).reads r i, ℓ < m := fun r _ i hi => by
    change i < n at hi
    refine ⟨fun ℓ h => ?_, fun ℓ h => ?_⟩
    · change ℓ ∈ [i] at h
      rw [List.mem_singleton] at h
      omega
    · change ℓ ∈ [n - 1 - i] at h
      rw [List.mem_singleton] at h
      omega
  have h := v_self_all (Par.Rounds.Test.swap n) (B := m) hD
  refine ⟨⟨fun L X hC o hA => ?_, fun L X hC hX => ?_, fun L X hC hX => ?_, h.2.2.2,
    fun md hmd => ?_⟩, fun L X hC o hA => ?_, fun L X hC hX => ?_, fun L X hC hX => ?_⟩
  · obtain ⟨f, hf, hb, hv⟩ := h.1 L X hC o hA
    exact ⟨f, hf, hb, copy_read A read hm h64 hx junk hv⟩
  · obtain ⟨f, hf, hb, hv⟩ := h.2.1 L X hC hX
    exact ⟨f, hf, hb, copy_read A read hm h64 hx junk hv⟩
  · obtain ⟨f, hf, hb, hv⟩ := h.2.2.1 L X hC hX
    exact ⟨f, hf, hb, copy_read A read hm h64 hx junk hv⟩
  · obtain ⟨X, hC, hS, hA, hO, -, hE⟩ := s_lin_disj (Par.Rounds.Test.swap n) (B := m) hmd hB hD
    exact ⟨X, hC, hS, hA, hO, hE⟩
  · obtain ⟨f, hf, hb, hv⟩ := h.1 L X hC o hA
    exact ⟨f, hf, hb, copy_val A read hm h64 hx junk hC hv⟩
  · obtain ⟨f, hf, hb, hv⟩ := h.2.1 L X hC hX
    exact ⟨f, hf, hb, copy_val A read hm h64 hx junk hC hv⟩
  · obtain ⟨f, hf, hb, hv⟩ := h.2.2.1 L X hC hX
    exact ⟨f, hf, hb, copy_val A read hm h64 hx junk hC hv⟩

/-- **TorchLean's two-round shared copy at every lane count and every buffer size** (B409; every
`n`, every `m`, every block `b` with `(b + 1) * n < 2 ^ 64`, every arithmetic `A`, every reader
whose input `0` at the thread index of each lane `ℓ < n` of the block is `xs ℓ`, and every
starting storage `junk`): `runBlock` stores `xs (n - 1 - ℓ)` for the lane `ℓ` when `n ≤ m` and is
`undefined` when `m < n` (the lane `m` writes past the array, `copy_undef`); at `n ≤ m`,
`CopyRuns` and `CopyAll` (on every execution PTX95 allows, every SC-consistent one and every one
the HSA model allows, of every candidate in `Frag.Cands`, the read of each lane in each round reads
from the mirrored lane's write of that round and returns, at the candidate's own values, the value
`runBlock` stores; `copy_runs`); at `m < n`, no candidate is in `Frag.Cands` of
`sQ md (swap n) m` at any `md` and launch (`copy_not_inb`): TorchLean's semantics is undefined and
the fragment program faults. -/
theorem copy_all {α : Type} (A : TorchLean.Kernel.Arithmetic α)
    (read : TorchLean.Kernel.Reader α) {n m b : ℕ} (h64 : (b + 1) * n < 2 ^ 64)
    (xs : ℕ → α) (hx : ∀ ℓ < n, read 0 (TorchLean.Kernel.Block.thread n b ℓ) = .ok (xs ℓ))
    (junk : TorchLean.Kernel.Block.Shared α) :
    (copyB α n m).runBlock A read b junk =
      (if n ≤ m then pure (((List.range n).map fun ℓ =>
        [(TorchLean.Kernel.Block.thread n b ℓ, xs (n - 1 - ℓ))]).flatten)
      else TorchLean.Kernel.Block.undefined) ∧
    (n ≤ m → CopyRuns n m b A read junk ∧ CopyAll n m b A read junk xs) ∧
    (m < n → ∀ md L X, ¬ Cands (sQ md (Par.Rounds.Test.swap n) m) L X) := by
  by_cases hm : n ≤ m
  · rw [ite_eq_left hm]
    exact ⟨copy_runBlock A read hm h64 xs hx junk, fun _ => copy_runs A read hm h64 hx junk,
      fun h => absurd hm (Nat.not_le_of_lt h)⟩
  · rw [ite_eq_right hm]
    have hm' : m < n := Nat.lt_of_not_le hm
    exact ⟨copy_undef A read hm' h64 xs hx junk, fun h => absurd h hm,
      fun _ _ _ _ hC => copy_not_inb hm' hC.2.1⟩

/-- **`Block.runBlock_hw` for TorchLean's two-round shared copy** (F1; every lane count `n`,
every buffer size `m ≥ n`, every block `b` with `(b + 1) * n < 2 ^ 64`, every arithmetic `A`,
every reader whose input `0` at the thread index of each lane `ℓ < n` of the block is `xs ℓ`,
and every starting storage `junk`): TorchLean's `runBlock` stores `xs (n - 1 - ℓ)` for the lane
`ℓ` (`copy_runBlock`), and `CopyRuns`: on every execution PTX95 allows (every option), every
SC-consistent one and every one the HSA model allows, of every candidate in `Frag.Cands` of the
copy's fragment program at every launch, the read of each lane in each round returns the value
`runBlock` stores for it, at values whose writes carry TorchLean's staged values; no candidate
has a data race; and a candidate every model allows exists at `ringL n`. The machine's round
value theorem at the contracts' instances: `v_self_all` (`v_ptx95_all`, `v_sc_all`,
`v_hsa_all`, `v_noRace`) at `swap n`, `copy_read`, and `s_lin_disj` for the existence; since
round 195 the corollary of `copy_all` at `n ≤ m` (B409), statement unchanged. -/
theorem copy_hw {α : Type} (A : TorchLean.Kernel.Arithmetic α)
    (read : TorchLean.Kernel.Reader α) {n m b : ℕ} (hm : n ≤ m) (h64 : (b + 1) * n < 2 ^ 64)
    (xs : ℕ → α) (hx : ∀ ℓ < n, read 0 (TorchLean.Kernel.Block.thread n b ℓ) = .ok (xs ℓ))
    (junk : TorchLean.Kernel.Block.Shared α) :
    (copyB α n m).runBlock A read b junk =
      pure (((List.range n).map fun ℓ =>
        [(TorchLean.Kernel.Block.thread n b ℓ, xs (n - 1 - ℓ))]).flatten) ∧
    CopyRuns n m b A read junk := by
  have h := copy_all A read (m := m) h64 xs hx junk
  rw [ite_eq_left hm] at h
  exact ⟨h.1, (h.2.1 hm).1⟩

/-! ## Two instances -/

/-- The reader of the instances: the input at an index is the index. -/
def copyRead : TorchLean.Kernel.Reader ℕ := fun _ i => .ok i.toNat

/-- **Two instances of the copy** (every arithmetic `A` and starting storage `junk`): at `n = 2`
lanes, `m = 2` slots and the block `0`, and at `n = 4` lanes, `m = 6` slots and the block `3`,
reading the thread index (`copyRead`), `runBlock` stores the mirrored lane's index (computed)
and `CopyRuns` holds, `copy_hw` with every premise discharged. -/
theorem copy_insts (A : TorchLean.Kernel.Arithmetic ℕ) (junk : TorchLean.Kernel.Block.Shared ℕ) :
    (copyB ℕ 2 2).runBlock A copyRead 0 junk = pure [(0, 1), (1, 0)] ∧
      CopyRuns 2 2 0 A copyRead junk ∧
    (copyB ℕ 4 6).runBlock A copyRead 3 junk = pure [(12, 15), (13, 14), (14, 13), (15, 12)] ∧
      CopyRuns 4 6 3 A copyRead junk := by
  have h2 := copy_hw A copyRead (n := 2) (m := 2) (b := 0) (by norm_num) (by norm_num)
    (fun ℓ => 0 * 2 + ℓ) (fun ℓ hℓ => congrArg Except.ok
      (TorchLean.Nat.toNat_toUInt64_of_lt (by omega))) junk
  have h4 := copy_hw A copyRead (n := 4) (m := 6) (b := 3) (by norm_num) (by norm_num)
    (fun ℓ => 3 * 4 + ℓ) (fun ℓ hℓ => congrArg Except.ok
      (TorchLean.Nat.toNat_toUInt64_of_lt (by omega))) junk
  exact ⟨h2.1.trans rfl, h2.2, h4.1.trans rfl, h4.2⟩

/-- **Instances of `copy_all` at three sizes** (B409; every arithmetic `A` and starting storage
`junk`, reading the thread index, `copyRead`): `CopyAll` at `n = 2`, `m = 2`, block `0` and at
`n = 4`, `m = 6`, block `3`, and at `n = 4` lanes, `m = 2` slots and the block `1` (`m < n`)
`runBlock` is `undefined` and no candidate is in `Frag.Cands` of `sQ md (swap 4) 2` at any `md`
and launch. -/
theorem copy_all_insts (A : TorchLean.Kernel.Arithmetic ℕ)
    (junk : TorchLean.Kernel.Block.Shared ℕ) :
    CopyAll 2 2 0 A copyRead junk (fun ℓ => 0 * 2 + ℓ) ∧
    CopyAll 4 6 3 A copyRead junk (fun ℓ => 3 * 4 + ℓ) ∧
    (copyB ℕ 4 2).runBlock A copyRead 1 junk = TorchLean.Kernel.Block.undefined ∧
    ∀ md L X, ¬ Cands (sQ md (Par.Rounds.Test.swap 4) 2) L X := by
  have h2 := copy_all A copyRead (n := 2) (m := 2) (b := 0) (by norm_num)
    (fun ℓ => 0 * 2 + ℓ) (fun ℓ hℓ => congrArg Except.ok
      (TorchLean.Nat.toNat_toUInt64_of_lt (by omega))) junk
  have h4 := copy_all A copyRead (n := 4) (m := 6) (b := 3) (by norm_num)
    (fun ℓ => 3 * 4 + ℓ) (fun ℓ hℓ => congrArg Except.ok
      (TorchLean.Nat.toNat_toUInt64_of_lt (by omega))) junk
  have h1 := copy_all A copyRead (n := 4) (m := 2) (b := 1) (by norm_num)
    (fun ℓ => 1 * 4 + ℓ) (fun ℓ hℓ => congrArg Except.ok
      (TorchLean.Nat.toNat_toUInt64_of_lt (by omega))) junk
  rw [ite_eq_right (show ¬ (4 : ℕ) ≤ 2 by norm_num)] at h1
  exact ⟨(h2.2.1 (by norm_num)).2, (h4.2.1 (by norm_num)).2, h1.1, h1.2.2 (by norm_num)⟩

/-! ## The control: the program without its barriers -/

/-- The start in the thread `a` of `sQ md P B` of its round `r` (`vst` at `sQ`'s one-byte words
and counts). -/
abbrev sst (md : ℕ) (P : Rounds ℕ) (a r : ℕ) : ℕ :=
  vst md (fun _ _ => 1) (fun r i => (P.writes r i).length) (fun r i => (P.reads r i).length)
    (fun r i j => (P.writes r i).getD j 0) (fun r i j => (P.reads r i).getD j 0) a r

/-- The round `r < r'` of the thread `a` of `sQ 0 P B` ends before its round `r'` starts. -/
theorem sst_lt (P : Rounds ℕ) {a r r' : ℕ} (h : r < r') :
    sst 0 P a r + ((P.writes r a).length + (P.reads r a).length) ≤ sst 0 P a r' :=
  vst_lt 0 (fun _ _ => 1) (fun r i => (P.writes r i).length) (fun r i => (P.reads r i).length)
    (fun r i j => (P.writes r i).getD j 0) (fun r i j => (P.reads r i).getD j 0) (a := a) h

/-- **`sQ md P B` is in bounds** when each location of `P` is below `B` (every `md`, `P` and `B`;
`v_inb` at one-byte words). -/
theorem s_inb (md : ℕ) (P : Rounds ℕ) {B : ℕ}
    (hB : ∀ r < P.rounds, ∀ i < P.workers, (∀ ℓ ∈ P.writes r i, ℓ < B) ∧
      ∀ ℓ ∈ P.reads r i, ℓ < B) :
    (sQ md P B).InBounds := by
  have hw : ∀ (l : List ℕ), (∀ ℓ ∈ l, ℓ < B) → ∀ j < l.length, l.getD j 0 % 1 = 0 ∧
      l.getD j 0 + 1 ≤ B := fun l h j hj => ⟨Nat.mod_one _, by
    rw [List.getD_eq_getElem?_getD, List.getElem?_eq_getElem hj, Option.getD_some]
    exact h _ (List.getElem_mem _)⟩
  exact v_inb fun r hr i hi => ⟨Nat.one_pos, hw _ (hB r hr i hi).1, hw _ (hB r hr i hi).2⟩

/-- **The labels of `sQ 0 P B`** (every round program `P` over bytes, `B` and position `x`): weak,
and a one-byte write of the byte `(P.writes r x.1.1).getD o 0` at the offset `o` of a round `r` of
its thread, a read or an exit (`wsync 0` is empty: no barrier and no fence). -/
theorem s0_label (P : Rounds ℕ) {B : ℕ} (x : InstrPos (sQ 0 P B)) :
    (((posLabel _ x).kind = .write ∧ (posLabel _ x).size = 1 ∧ ∃ r o, r < P.rounds ∧
        o < (P.writes r x.1.1).length ∧ x.1.2 = sst 0 P x.1.1 r + o ∧
        (posLabel _ x).addr = (P.writes r x.1.1).getD o 0) ∨
      (posLabel _ x).kind = .read ∨ (posLabel _ x).kind = .exit) ∧
    (posLabel _ x).sem = .weak := by
  cases h : ((sQ 0 P B).instrs x.1.1)[x.1.2]? with
  | none =>
    have := posLabel_exit h
    exact ⟨.inr (.inr this.1), this.2⟩
  | some ins =>
    obtain ⟨r, o, -, hr, -, hx, ho⟩ := vsplit x h
    have hm := List.mem_of_getElem? ho
    simp only [mblk, wsync, List.nil_append, List.append_nil, List.mem_append, List.mem_map,
      List.mem_range] at hm
    rcases hm with ⟨d, -, rfl⟩ | ⟨d, -, rfl⟩
    · have hs := posLabel_st h
      obtain ⟨ho', hc, -⟩ := mblk_st ho
      exact ⟨.inl ⟨hs.1, hs.2.2.2, r, o, hr, ho', hx, hs.2.2.1.trans hc⟩, hs.2.1⟩
    · have hl := posLabel_ld h
      exact ⟨.inr (.inl hl.1), hl.2.1⟩

/-- **A round program without its barriers reads the initial value** (every round
program `P` over bytes, `B` at which `sQ 0 P B` is in bounds, round `r`, worker `i` and read
`j` of the worker `i` in the round `r` whose byte `ℓ` the worker writes in no round up to `r`):
`sQ 0 P B`, `sQ 1 P B` without its arrives and waits, has a numbering `e` of its positions such
that the load `p` of that read reads `ℓ` from no write (`Cand.ReadsInit`) both in `linSep _ e`, a
candidate in `Frag.Cands` at `ringL P.workers` that PTX95 allows at every option, and in the
candidate of the numbering, in `Frag.Cands` at `ringL P.workers`, HSA-consistent and
SC-consistent; the two differ in coherence only. The numbering is `lin_first`'s, with `p` before
every position of the other threads (`lin_readsInit`; `linSep_allowed`, `weak_amd`). -/
theorem s0_stale (P : Rounds ℕ) {B : ℕ} (hB : (sQ 0 P B).InBounds) {r i j : ℕ}
    (hr : r < P.rounds) (hi : i < P.workers) (hj : j < (P.reads r i).length)
    (hown : ∀ r' ≤ r, (P.reads r i).getD j 0 ∉ P.writes r' i) :
    ∃ (N : ℕ) (e : InstrPos (sQ 0 P B) ≃ Fin N) (p : InstrPos (sQ 0 P B)),
      p.1 = (i, sst 0 P i r + ((P.writes r i).length + j)) ∧
      Cands (sQ 0 P B) (ringL P.workers) (linSep _ e) ∧ (∀ o, (linSep _ e).Allowed o) ∧
      (linSep _ e).ReadsInit (e p) ((P.reads r i).getD j 0) ∧
      Cands (sQ 0 P B) (ringL P.workers) (linTr _ e).toCand ∧
      (linTr _ e).toCand.AMDConsistent ∧ (linTr _ e).toCand.SCConsistent ∧
      (linTr _ e).toCand.ReadsInit (e p) ((P.reads r i).getD j 0) := by
  have hP : (sQ 0 P B).Placed (ringL P.workers) := v_placed 0 _ _ _ _ _ _ _ B
  have hW : AllWeak (sQ 0 P B) := fun x => by
    refine ⟨(s0_label P x).2, ?_⟩
    rcases (s0_label P x).1 with ⟨h, -⟩ | h | h
    · exact .inr (.inl h)
    · exact .inl h
    · exact .inr (.inr h)
  have hlen : sst 0 P i r + ((P.writes r i).length + j) ≤ ((sQ 0 P B).instrs i).length := by
    have h1 := sst_lt P (a := i) (Nat.lt_add_one r)
    have h2 : sst 0 P i (r + 1) ≤ ((sQ 0 P B).instrs i).length := by
      rw [vlen hi]
      exact bl_le _ hr
    omega
  let p : InstrPos (sQ 0 P B) :=
    ⟨(i, sst 0 P i r + ((P.writes r i).length + j)), by rw [vthreads]; exact hi, hlen⟩
  have hget : ((sQ 0 P B).instrs p.1.1)[p.1.2]? =
      some (.ld 1 ((P.reads r i).getD j 0) 1 .weak .cta) := by
    have h := mblk_ld_at (md := 0) (z := 1) (p := (P.writes r i).length)
      (q := (P.reads r i).length) (a := fun j => (P.writes r i).getD j 0)
      (b := fun j => (P.reads r i).getD j 0) hj
    exact (vget (md := 0) (B := B) hi hr (by show _ < _ + _ + 2 * 0; omega)).trans h
  obtain ⟨hk, -, ha, hs⟩ := posLabel_ld hget
  have hpr : (posLabel _ p).IsRead := .inl hk
  have hpl : (posLabel _ p).Byte ((P.reads r i).getD j 0) :=
    ⟨.inl hpr, by rw [ha], by rw [ha, hs]; omega⟩
  obtain ⟨N, e, he, hfirst⟩ := lin_first _ p
  have hnw : ∀ x, PosPo _ x p → (posLabel _ x).IsWrite →
      ¬ (posLabel _ x).Byte ((P.reads r i).getD j 0) := fun x hx hxw hxb => by
    have hxi : x.1.1 = i := hx.1
    have hxl : x.1.2 < sst 0 P i r + ((P.writes r i).length + j) := hx.2
    rcases (s0_label P x).1 with ⟨-, hs', r', o, -, ho, hxo, ha'⟩ | hk' | hk'
    · obtain ⟨-, h1, h2⟩ := hxb
      rw [ha'] at h1 h2
      rw [hs'] at h2
      rw [hxi] at ho hxo h1 h2
      have hrr : r' ≤ r := by
        by_contra hc
        have := sst_lt P (a := i) (show r < r' by omega)
        omega
      refine hown r' hrr ?_
      rw [show (P.reads r i).getD j 0 = (P.writes r' i).getD o 0 by omega,
        List.getD_eq_getElem?_getD, List.getElem?_eq_getElem ho, Option.getD_some]
      exact List.getElem_mem _
    · rcases hxw with w | w <;> rw [hk'] at w <;> cases w
    · rcases hxw with w | w <;> rw [hk'] at w <;> cases w
  obtain ⟨h1, h2⟩ := lin_readsInit e he hfirst hpr hpl hnw
  exact ⟨N, e, p, rfl, linSep_cands hP hB e he, linSep_allowed hW e, h2, lin_cands hP hB e he,
    weak_amd hW e, (PTX.Interleaving.scConsistent_iff (weak_valid hW e)).2
      ⟨fun _ _ h => h.1.2, fun _ _ h => h.1.2⟩, h1⟩

/-- **Round 197's control at an external valuation: without the barriers a load of the copy reads
from no write** (`n` lanes, `m` slots, block `b`, arithmetic `A`, reader `read`, storage `junk`,
inputs `xs`, round `r`, lane `i`; audit 198 M1, round 197's `CopyStale`, statement unchanged):
the fragment program `sQ 0 (swap n) m`, the copy `sQ 1 (swap n) m` without its arrives and waits,
has a numbering `e` of its positions such that the load `p` of the lane `i` in the round `r` reads
its byte `n - 1 - i` from no write both in `linSep _ e`, a candidate in `Frag.Cands` at `ringL n`
that PTX95 allows at every option, and in the candidate of the numbering, in `Frag.Cands` at
`ringL n`, HSA-consistent and SC-consistent (the two differ in coherence only). The value compared
is not a reply of the hardware: it is `rfVal`'s valuation of the candidate, supplied from outside
the program, with the write values `xs` and the initial values `junk`'s slots (one state for the
valuation and for `runBlock`); when `junk`'s slot `n - 1 - i` is not `xs (n - 1 - i)`, the entry
`i` of what `runBlock` stores is not the lane `i` with that valuation's value. The control at Frag
runs, with the run's own reply and initial memory, is GPUCoreTest/RoundsCtl.lean's
`copy_stale`. -/
def VCopyStale {α : Type} (n m b : ℕ) (A : TorchLean.Kernel.Arithmetic α)
    (read : TorchLean.Kernel.Reader α) (junk : TorchLean.Kernel.Block.Shared α) (xs : ℕ → α)
    (r : Fin 2) (i : Fin n) : Prop :=
  ∃ (N : ℕ) (e : InstrPos (sQ 0 (Par.Rounds.Test.swap n) m) ≃ Fin N)
    (p : InstrPos (sQ 0 (Par.Rounds.Test.swap n) m)),
    p.1 = ((i : ℕ), 2 * (r : ℕ) + 1) ∧
    Cands (sQ 0 (Par.Rounds.Test.swap n) m) (ringL n) (linSep _ e) ∧
    (∀ o, (linSep _ e).Allowed o) ∧ (linSep _ e).ReadsInit (e p) (n - 1 - i) ∧
    Cands (sQ 0 (Par.Rounds.Test.swap n) m) (ringL n) (linTr _ e).toCand ∧
    (linTr _ e).toCand.AMDConsistent ∧ (linTr _ e).toCand.SCConsistent ∧
    (linTr _ e).toCand.ReadsInit (e p) (n - 1 - i) ∧
    ∀ out, (copyB α n m).runBlock A read b junk = pure out →
      junk 0 (n - 1 - i).toUInt64 ≠ xs (n - 1 - i) →
      out[(i : ℕ)]? ≠ some (TorchLean.Kernel.Block.thread n b i, rfVal (linSep _ e)
        (fun _ ℓ => xs ℓ) (fun ℓ => junk 0 ℓ.toUInt64) (e p) (n - 1 - i)) ∧
      out[(i : ℕ)]? ≠ some (TorchLean.Kernel.Block.thread n b i, rfVal (linTr _ e).toCand
        (fun _ ℓ => xs ℓ) (fun ℓ => junk 0 ℓ.toUInt64) (e p) (n - 1 - i))

/-- **Round 197's control at an external valuation** (every `n` at which no lane is its own
mirror, `m ≥ n`, block `b` with `(b + 1) * n < 2 ^ 64`, arithmetic, reader whose input `0` at the
block's thread indices is `xs`, storage, round `r` and lane `i`; round 197's `copy_stale`,
statement and proof unchanged): `VCopyStale`, by `s0_stale` at `swap n` (the lane `i` writes only
its byte `i ≠ n - 1 - i`), `rfVal_none` (the valuation gives `junk`'s slot, not a hardware reply)
and `copy_runBlock` (`runBlock` stores `xs (n - 1 - i)`). -/
theorem vcopy_stale {α : Type} (A : TorchLean.Kernel.Arithmetic α)
    (read : TorchLean.Kernel.Reader α) {n m b : ℕ} (hn : ∀ i < n, n - 1 - i ≠ i) (hm : n ≤ m)
    (h64 : (b + 1) * n < 2 ^ 64) {xs : ℕ → α}
    (hx : ∀ ℓ < n, read 0 (TorchLean.Kernel.Block.thread n b ℓ) = .ok (xs ℓ))
    (junk : TorchLean.Kernel.Block.Shared α) (r : Fin 2) (i : Fin n) :
    VCopyStale n m b A read junk xs r i := by
  have hi : (i : ℕ) < n := i.2
  have hB : (sQ 0 (Par.Rounds.Test.swap n) m).InBounds := s_inb 0 _ fun r' _ i' hi' => by
    change i' < n at hi'
    refine ⟨fun ℓ h => ?_, fun ℓ h => ?_⟩
    · change ℓ ∈ [i'] at h
      rw [List.mem_singleton] at h
      omega
    · change ℓ ∈ [n - 1 - i'] at h
      rw [List.mem_singleton] at h
      omega
  obtain ⟨N, e, p, hp, h1, h2, h3, h4, h5, h6, h7⟩ :=
    s0_stale (Par.Rounds.Test.swap n) hB (r := r) (i := i) (j := 0) r.2 hi (Nat.one_pos)
      fun r' _ h => hn i hi (List.mem_singleton.1 h)
  have hp' : p.1 = ((i : ℕ), 2 * (r : ℕ) + 1) := by
    rw [hp]
    rcases r with ⟨_ | _ | _, hr⟩
    · rfl
    · rfl
    · omega
  have hout : ∀ out, (copyB α n m).runBlock A read b junk = pure out →
      out[(i : ℕ)]? = some (TorchLean.Kernel.Block.thread n b i, xs (n - 1 - i)) :=
    fun out hout => by
      rw [← copy_pure_inj ((copy_runBlock A read hm h64 xs hx junk).symm.trans hout),
        copy_flatten (fun ℓ => (TorchLean.Kernel.Block.thread n b ℓ, xs (n - 1 - ℓ))),
        List.getElem?_map, List.getElem?_range hi]
      rfl
  refine ⟨N, e, p, hp', h1, h2, h3, h4, h5, h6, h7, fun out ho hj => ?_⟩
  rw [hout out ho, rfVal_none (ℓ := n - 1 - i) h3.2.2, rfVal_none (ℓ := n - 1 - i) h7.2.2]
  exact ⟨fun h => hj (congrArg Prod.snd (Option.some.inj h)).symm,
    fun h => hj (congrArg Prod.snd (Option.some.inj h)).symm⟩


/-- **Round 197's controls at an external valuation, at two sizes** (every arithmetic and storage,
reading the thread index, `copyRead`, each round and lane; round 197's `copy_controls`, statement
and proof unchanged): `vcopy_stale` at `n = 2`, `m = 2`, block `0` and at `n = 4`, `m = 6`, block
`3`, the mirrors by `decide`. -/
theorem vcopy_controls (A : TorchLean.Kernel.Arithmetic ℕ)
    (junk : TorchLean.Kernel.Block.Shared ℕ) :
    (∀ r i, VCopyStale 2 2 0 A copyRead junk (fun ℓ => 0 * 2 + ℓ) r i) ∧
      ∀ r i, VCopyStale 4 6 3 A copyRead junk (fun ℓ => 3 * 4 + ℓ) r i :=
  ⟨fun r i => vcopy_stale A copyRead (by decide) (by norm_num) (by norm_num)
      (fun ℓ hℓ => congrArg Except.ok (TorchLean.Nat.toNat_toUInt64_of_lt (by omega))) junk r i,
    fun r i => vcopy_stale A copyRead (by decide) (by norm_num) (by norm_num)
      (fun ℓ hℓ => congrArg Except.ok (TorchLean.Nat.toNat_toUInt64_of_lt (by omega))) junk r i⟩

/-- The reader of round 196's graph control: every input is `1`. -/
def copyOne : TorchLean.Kernel.Reader ℕ := fun _ _ => .ok 1

/-- **The graph control of the copy: without the barriers a read of `swap n` reads from no
write** (a statement about the machine's graphs, not about Frag runs or a vendor model; every `n`
at which no lane is its own mirror, `m ≥ n`, block `b` with `(b + 1) * n < 2 ^ 64`, arithmetic,
reader whose input `0` at the block's thread indices is `xs`, storage `junk`, initial values
`init`, round `r` and lane `i` with `init (n - 1 - i) ≠ xs (n - 1 - i)`): the graph of `swap n`
without its barriers in which no read reads from a write has the laws
(`Par.Rounds.Test.swap_stale`), and at the values that every read returns `init` and every write
carries the input `xs` its lane stages, which meet `par_value`'s premises there and TorchLean's
stage (`copy_stage`), the read of the lane `i` in the round `r` returns `init (n - 1 - i)`, not
the `xs (n - 1 - i)` that `runBlock` stores for the lane `i` (`copy_runBlock`). The initial
values are a valuation of the graph, not the storage `junk` nor a program's memory. The hardware
control, at Frag runs of the register copy, is GPUCoreTest/RoundsCtl.lean's `copy_stale`. -/
theorem copy_gstale {α : Type} (A : TorchLean.Kernel.Arithmetic α)
    (read : TorchLean.Kernel.Reader α) {n m b : ℕ} (hn : ∀ i < n, n - 1 - i ≠ i) (hm : n ≤ m)
    (h64 : (b + 1) * n < 2 ^ 64) {xs : ℕ → α}
    (hx : ∀ ℓ < n, read 0 (TorchLean.Kernel.Block.thread n b ℓ) = .ok (xs ℓ))
    (junk : TorchLean.Kernel.Block.Shared α) (init : ℕ → α) (r : Fin 2) (i : Fin n)
    (hne : init (n - 1 - i) ≠ xs (n - 1 - i)) :
    ((Par.Rounds.Test.swap n).execGraph false fun _ _ _ => False).Laws ∧
    ∃ (rv wv : (Par.Rounds.Test.swap n).Ev → ℕ → α),
      (∀ w r ℓ, ((Par.Rounds.Test.swap n).execGraph false fun _ _ _ => False).rf w r ℓ →
        rv r ℓ = wv w ℓ) ∧
      (∀ r ℓ, (Par.Rounds.Test.swap n).rloc r = some ℓ →
        (∀ w, ¬ ((Par.Rounds.Test.swap n).execGraph false fun _ _ _ => False).rf w r ℓ) →
          rv r ℓ = init ℓ) ∧
      (∀ x ℓ, (Par.Rounds.Test.swap n).wloc x = some ℓ →
        (copyB α n m).stage.run A read (x.1 : ℕ).toUInt64
          (TorchLean.Kernel.Block.thread n b x.2.1) = .ok [(0, ℓ.toUInt64, wv x ℓ)]) ∧
      ∀ out, (copyB α n m).runBlock A read b junk = pure out →
        out[(i : ℕ)]? ≠ some (TorchLean.Kernel.Block.thread n b i,
          rv (Par.Rounds.Test.rdEv n r i) (n - 1 - i)) := by
  refine ⟨(Par.Rounds.Test.swap_stale hn r i i).1, fun _ ℓ => init ℓ, fun _ ℓ => xs ℓ,
    fun _ _ _ h => h.elim, fun _ _ _ _ => rfl, fun x ℓ hx' => ?_, fun out hout => ?_⟩
  · have hℓ : ℓ = x.2.1 := by
      rcases x with ⟨r', i', j | _ | _ | _ | _ | _⟩ <;> simp [wloc] at hx'
      simp [Par.Rounds.Test.swap] at hx'
      exact hx'.symm
    subst hℓ
    exact copy_stage A read x.2.1.2 h64 (hx _ x.2.1.2) _
  · rw [← copy_pure_inj ((copy_runBlock A read hm h64 xs hx junk).symm.trans hout),
      copy_flatten (fun ℓ => (TorchLean.Kernel.Block.thread n b ℓ, xs (n - 1 - ℓ))),
      List.getElem?_map, List.getElem?_range i.2]
    simpa using hne.symm

/-- **Round 196's stale read of the copy without the barriers** (a graph control; `n` lanes, `m`
slots, block `b`, arithmetic `A` over `ℕ`, storage `junk`, round `r`, lane `i`): with the
barriers removed, the graph of `swap n` in which no read reads from a write has the laws, and at
some values `rv`, `wv` and `init` that meet `par_value`'s premises there and give each write the
value TorchLean's stage writes (every input `1`, `copyOne`), the read of the lane `i` in the
round `r` does not return the value that `runBlock` stores for the lane `i`. Round 196's
`CopyStale`, statement unchanged. -/
def GCopyStale (n m b : ℕ) (A : TorchLean.Kernel.Arithmetic ℕ)
    (junk : TorchLean.Kernel.Block.Shared ℕ) (r : Fin 2) (i : Fin n) : Prop :=
  ((Par.Rounds.Test.swap n).execGraph false fun _ _ _ => False).Laws ∧
  ∃ (rv wv : (Par.Rounds.Test.swap n).Ev → ℕ → ℕ) (init : ℕ → ℕ),
    (∀ w r ℓ, ((Par.Rounds.Test.swap n).execGraph false fun _ _ _ => False).rf w r ℓ →
      rv r ℓ = wv w ℓ) ∧
    (∀ r ℓ, (Par.Rounds.Test.swap n).rloc r = some ℓ →
      (∀ w, ¬ ((Par.Rounds.Test.swap n).execGraph false fun _ _ _ => False).rf w r ℓ) →
        rv r ℓ = init ℓ) ∧
    (∀ x ℓ, (Par.Rounds.Test.swap n).wloc x = some ℓ →
      (copyB ℕ n m).stage.run A copyOne (x.1 : ℕ).toUInt64
        (TorchLean.Kernel.Block.thread n b x.2.1) = .ok [(0, ℓ.toUInt64, wv x ℓ)]) ∧
    ∀ out, (copyB ℕ n m).runBlock A copyOne b junk = pure out →
      out[(i : ℕ)]? ≠
        some (TorchLean.Kernel.Block.thread n b i, rv (Par.Rounds.Test.rdEv n r i) (n - 1 - i))

/-- **Round 196's graph control** (every `n` at which no lane is its own mirror, `m ≥ n`, block
`b` with `(b + 1) * n < 2 ^ 64`, arithmetic over `ℕ`, storage, round `r` and lane `i`):
`GCopyStale`, `copy_gstale` at `copyOne` (every input `1`) and the initial values `0`. Shift
196's `copy_stale`, statement unchanged. -/
theorem gcopy_stale (A : TorchLean.Kernel.Arithmetic ℕ) {n m b : ℕ} (hn : ∀ i < n, n - 1 - i ≠ i)
    (hm : n ≤ m) (h64 : (b + 1) * n < 2 ^ 64) (junk : TorchLean.Kernel.Block.Shared ℕ)
    (r : Fin 2) (i : Fin n) : GCopyStale n m b A junk r i :=
  (copy_gstale A copyOne hn hm h64 (xs := fun _ => 1) (fun _ _ => rfl) junk (fun _ => 0) r i
    Nat.zero_ne_one).imp_right fun ⟨rv, wv, h⟩ => ⟨rv, wv, fun _ => 0, h⟩

/-- **Round 196's graph controls at two sizes** (every arithmetic over `ℕ` and storage, each round
and lane): `gcopy_stale` at `n = 2`, `m = 2`, block `0` and at `n = 4`, `m = 6`, block `3`, the
mirrors by `decide`. Round 196's `copy_controls`, statement unchanged. -/
theorem gcopy_controls (A : TorchLean.Kernel.Arithmetic ℕ)
    (junk : TorchLean.Kernel.Block.Shared ℕ) :
    (∀ r i, GCopyStale 2 2 0 A junk r i) ∧ ∀ r i, GCopyStale 4 6 3 A junk r i :=
  ⟨fun r i => gcopy_stale A (by decide) (by norm_num) (by norm_num) junk r i,
    fun r i => gcopy_stale A (by decide) (by norm_num) (by norm_num) junk r i⟩

end GPUCore.Par.Rounds.FragTest
