module

public import GPUCore.Fault
public import GPUCore.Lint
public import GPUCore.Registry.NVIDIA

/-!
# The multimem fault of PTX ISA 9.5

LANES.md A8 (BUGS.md B119): the stated rule of PTX ISA 9.5 §8.2.3 on multimem addresses,
PTX-8.2.3-MULTIMEM, as the fault `multimemMisuse` of GPUCore/Fault.lean, over programs of memory
accesses of threads.

* `PTXMultimem.Access`: a memory access, by a `multimem.*` operation or a `.multimem` fabric
  instruction or by another memory operation, at an address. `PTXMultimem.MultimemProg`: the
  accesses of each thread and, as its parameter, the multimem addresses.
* The clause `PTXMultimem.Misuse` (PTX-8.2.3-MULTIMEM), the fault `multimemMisuse`.
* `PTXMultimem.multimemSched`: the schedule machine (`Sched` of GPUCore/Fault.lean) of these
  programs, whose step `PTXMultimem.multimemStep` runs the next access of a thread; a program's
  `AgentProg.Triggers` and `AgentProg.FaultFree` are whether the run of some schedule shows the
  fault, decided by `decide`. The rule constrains each access alone, so the interleaving does not
  matter: some schedule meets the fault exactly when some access of some thread shows it.
* `PTXMultimem.triggers_iff_misuse` and `PTXMultimem.faultFree_iff_noMisuse`: for
  every program, the schedule machine's `Triggers` and `FaultFree` are the direct check of the
  module before the schedule machine (68b0f7e6), some access of some thread with `Misuse` and none.

Departures: the values, sizes and memory model of the accesses are not transcribed, nor the
devices a multimem address points to.
-/

@[expose] public section

namespace GPUCore.PTXMultimem

/-- A memory access of a thread. -/
structure Access where
  /-- Whether the access is by a `multimem.*` operation or a fabric instruction with the
  `.multimem` qualifier. -/
  multimem : Bool
  /-- The address. -/
  addr : Nat
  deriving DecidableEq, Repr

/-- A program of the memory accesses of threads: the accesses of each thread, in program order,
and, as its parameter `par`, whether each address is a multimem address. -/
abbrev MultimemProg := AgentProg Access (Nat → Bool)

/-- **multimemMisuse**, PTX ISA 9.5 §8.2.3: "Only multimem.* operations and fabric instructions
with the .multimem qualifier are valid on multimem addresses. That is, the behavior of accessing a
multimem address in any other memory operation is undefined." The access `x` of a program `P` is
at a multimem address and is by neither. -/
@[clause Registry.ptx_multimem]
def Misuse (P : MultimemProg) (x : Access) : Prop := (P.par x.addr && !x.multimem) = true

/-- `Misuse` is decidable: it is an equality of Booleans. -/
instance (P : MultimemProg) (x : Access) : Decidable (Misuse P x) := instDecidableEqBool _ _

/-- The initial state of a run of the program `P`, the accesses each thread has left: all of its
accesses. -/
def multimemInit (P : MultimemProg) : Nat → List Access := fun a => P.code.getD a []

/-- One step of the thread `a` of `P` at `σ`, the accesses each thread has left: `none` when `a`
has no access left (the step is skipped); otherwise its next access `x` runs, and the step gives
the fault `multimemMisuse` when `Misuse` holds of `x`, else the accesses left after `x`. -/
def multimemStep (P : MultimemProg) (σ : Nat → List Access) (a : Nat) :
    Option (Except Fault (Nat → List Access)) :=
  match σ a with
  | [] => none
  | x :: rest =>
    if Misuse P x then some (.error .multimemMisuse)
    else some (.ok fun b => if b = a then rest else σ b)

/-- The schedule machine of the programs of memory accesses (`Sched` of GPUCore/Fault.lean): the
initial state `multimemInit`, the step `multimemStep`, and no check at the end of a schedule. A
program's `AgentProg.Triggers` and `AgentProg.FaultFree` are those of this machine. -/
instance multimemSched : Sched Access (Nat → Bool) (Nat → List Access) where
  start := multimemInit
  next := multimemStep

/-! ## The machine and the direct check -/

/-- Every instruction that the threads of `σ` have left is one of their instructions in `P`. -/
private def Within (P : MultimemProg) (σ : Nat → List Access) : Prop :=
  ∀ a x, x ∈ σ a → x ∈ P.code.getD a []

/-- A step of `multimemSched` that faults gives `multimemMisuse`, at an access with `Misuse`
that the thread has left; one that does not fault leaves each thread a part of what it had. -/
private theorem multimemStep_cases {P : MultimemProg} {σ : Nat → List Access} {a : Nat}
    {r : Except Fault (Nat → List Access)} (h : multimemStep P σ a = some r) :
    (∀ e, r = .error e → e = .multimemMisuse ∧ ∃ x ∈ σ a, Misuse P x) ∧
      ∀ σ', r = .ok σ' → ∀ b x, x ∈ σ' b → x ∈ σ b := by
  delta multimemStep at h
  split at h
  · cases h
  · rename_i x rest hx
    split at h
    · rename_i hm
      cases h
      exact ⟨fun e he => by cases he; exact ⟨rfl, x, hx ▸ List.mem_cons_self, hm⟩,
        fun σ' e => by cases e⟩
    · cases h
      refine ⟨fun e he => (by cases he), fun σ' e b y hy => ?_⟩
      cases e
      by_cases hb : b = a
      · subst hb
        simp only [ite_true] at hy
        rw [hx]
        exact List.mem_cons_of_mem _ hy
      · simp only [hb, ite_false] at hy
        exact hy

/-- A run of `multimemSched` from a state `Within` `P` that meets a fault meets
`multimemMisuse`, at an access of some thread of `P` with `Misuse`. -/
private theorem multimemRun_fault {P : MultimemProg} :
    ∀ (s : List Nat) (σ : Nat → List Access) (f : Fault), Within P σ → P.run σ s = some f →
      f = .multimemMisuse ∧ ∃ a, ∃ x ∈ P.code.getD a [], Misuse P x
  | [], _, _, _, h => by cases h
  | a :: s, σ, f, hw, h => by
    rw [AgentProg.run] at h
    have hq : Sched.next P σ a = multimemStep P σ a := rfl
    rw [hq] at h
    cases hn : multimemStep P σ a with
    | none => rw [hn] at h; exact multimemRun_fault s σ f hw h
    | some r =>
      rw [hn] at h
      obtain ⟨he, hk⟩ := multimemStep_cases hn
      cases r with
      | error e =>
        cases h
        obtain ⟨rfl, x, hx, hm⟩ := he _ rfl
        exact ⟨rfl, a, x, hw a x hx, hm⟩
      | ok σ' =>
        exact multimemRun_fault s σ' f (fun b x hx => hw b x (hk σ' rfl b x hx)) h

/-- A thread `i` that has the accesses `u` left, one of which has `Misuse`, meets
`multimemMisuse` along `m` steps of its own, when `u.length ≤ m`. -/
private theorem multimemRun_replicate {P : MultimemProg} {i : Nat} {x : Access}
    (hm : Misuse P x) :
    ∀ (u : List Access) (σ : Nat → List Access) (m : Nat), x ∈ u → σ i = u →
      u.length ≤ m → P.run σ (List.replicate m i) = some .multimemMisuse
  | [], _, _, hx, _, _ => by cases hx
  | y :: rest, σ, m, hx, hσ, hl => by
    obtain ⟨m, rfl⟩ : ∃ m', m = m' + 1 := ⟨m - 1, by simp at hl; omega⟩
    rw [List.replicate_succ, AgentProg.run]
    have hq : Sched.next P σ i = multimemStep P σ i := rfl
    rw [hq]
    have hs : multimemStep P σ i =
        if Misuse P y then some (.error .multimemMisuse)
        else some (.ok fun b => if b = i then rest else σ b) := by
      delta multimemStep
      rw [hσ]
    rw [hs]
    by_cases hy : Misuse P y
    · simp only [hy, ite_true]
    · simp only [hy, ite_false]
      have hr : x ∈ rest := by
        cases List.mem_cons.mp hx with
        | inl e => subst e; exact absurd hm hy
        | inr h => exact h
      exact multimemRun_replicate hm rest _ m hr (by simp) (by simp at hl; omega)

/-- For every program `P` of memory accesses, some schedule of `multimemSched` meets
`multimemMisuse` exactly when some access of some thread of `P` has `Misuse`. -/
@[stratum U]
theorem triggers_iff_misuse {P : MultimemProg} :
    P.Triggers .multimemMisuse ↔ ∃ t ∈ P.code, ∃ x ∈ t, Misuse P x := by
  constructor
  · rintro ⟨s, -, hr⟩
    obtain ⟨-, a, x, hx, hm⟩ := multimemRun_fault s _ _ (fun _ _ h => h) hr
    rw [List.getD_eq_getElem?_getD] at hx
    cases hg : P.code[a]? with
    | none => rw [hg] at hx; cases hx
    | some t => rw [hg] at hx; exact ⟨t, List.mem_of_getElem? hg, x, hx, hm⟩
  · rintro ⟨t, ht, x, hx, hm⟩
    obtain ⟨i, hi, rfl⟩ := List.mem_iff_getElem.mp ht
    have hd : P.code.getD i [] = P.code[i] := by
      rw [List.getD_eq_getElem?_getD, List.getElem?_eq_getElem hi]; rfl
    refine ⟨List.replicate P.size i, mem_schedules.mpr ⟨List.length_replicate, ?_⟩, ?_⟩
    · intro a ha
      rw [List.eq_of_mem_replicate ha]
      exact hi
    · exact multimemRun_replicate hm P.code[i] _ _ hx hd (AgentProg.length_le_size ht)

/-- For every program `P` of memory accesses, every schedule of `multimemSched` shows no fault
exactly when no access of any thread of `P` has `Misuse`. -/
@[stratum U]
theorem faultFree_iff_noMisuse {P : MultimemProg} :
    P.FaultFree ↔ ∀ t ∈ P.code, ∀ x ∈ t, ¬ Misuse P x := by
  constructor
  · intro hf t ht x hx hm
    obtain ⟨s, hs, hr⟩ := triggers_iff_misuse.mpr ⟨t, ht, x, hx, hm⟩
    rw [hf s hs] at hr
    cases hr
  · intro hn s hs
    cases hr : P.run (Sched.start P) s with
    | none => rfl
    | some f =>
      obtain ⟨he, -⟩ := multimemRun_fault s _ _ (fun _ _ h => h) hr
      subst he
      obtain ⟨t, ht, x, hx, hm⟩ := triggers_iff_misuse.mp ⟨s, hs, hr⟩
      exact absurd hm (hn t ht x hx)

end GPUCore.PTXMultimem
