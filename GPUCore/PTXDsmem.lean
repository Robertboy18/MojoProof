module

public import GPUCore.Lint
public import GPUCore.PTXBar

/-!
# The distributed shared memory fault of PTX ISA 9.5

LANES.md A8 (BUGS.md B119): the stated rule of PTX ISA 9.5 §2.2.2 on the shared memory of a peer
CTA of the cluster, PTX-2.2.2-PEER-SMEM, as the fault `peerSmem` of GPUCore/Fault.lean, over
programs of the CTAs of one cluster, with the cluster barrier of GPUCore/PTXBar.lean to order
them.

* `PTXDsmem.DsmemOp`: a barrier instruction of GPUCore/PTXBar.lean, or an access to the shared
  memory of a peer CTA. `PTXDsmem.DsmemState` and `PTXDsmem.dsmemStep`: a run, one instruction at
  a time; a barrier instruction runs as `PTXBar.barExec`, and blocks its CTA as it does there.
* The clause `PTXDsmem.PeerGone` (PTX-2.2.2-PEER-SMEM), the fault `peerSmem`.
* `PTXDsmem.dsmemSched`: the schedule machine (`Sched` of GPUCore/Fault.lean) of these programs;
  a program's `AgentProg.Triggers` and `AgentProg.FaultFree` are as in GPUCore/PTXBar.lean,
  decided by `decide`.

Theorems, for every program (BUGS.md B119):

* `PTXDsmem.not_triggers_of_local` and `PTXDsmem.peer_of_triggers`: a program triggers
  `peerSmem` only when some CTA accesses the shared memory of another CTA.
* `PTXDsmem.triggers_of_peer_first`: a program triggers `peerSmem` when some CTA accesses the
  shared memory of another CTA with only accesses to shared memory (no barrier instruction) before
  it, and `PTXDsmem.triggers_iff_peer`: for a program with no barrier instruction, it triggers
  `peerSmem` exactly when some CTA accesses the shared memory of another CTA. Which programs with
  barrier instructions before every such access trigger it is not characterized.

Readings and departures, each printed on its declaration:

* The agents of a program are the CTAs of one cluster, each one thread: an arrival at the cluster
  barrier is the CTA's.
* A CTA's shared memory exists once the CTA has run an instruction, and the CTA has exited once it
  has run all its instructions and waits at no barrier; an access to a peer's shared memory
  completes in the step that runs it.
* Not transcribed: the addresses and values of the accesses, `mapa`, and the memory model of the
  accesses.
-/

@[expose] public section

namespace GPUCore.PTXDsmem

open GPUCore.PTXBar (upd)

/-- An instruction of a CTA. -/
inductive DsmemOp where
  /-- A barrier instruction of GPUCore/PTXBar.lean. -/
  | bar (op : PTXBar.BarOp)
  /-- An access to the shared memory of the CTA `c` of the cluster (distributed shared memory),
  which completes when it runs. -/
  | peer (c : Nat)
  deriving DecidableEq, Repr

/-- A program of the CTAs of a cluster: the instructions of each CTA, in program order, and, as its
parameter `par`, the number of arrivals that completes a phase of each barrier object. -/
abbrev DsmemProg := AgentProg DsmemOp (PTXBar.Obj → Nat)

/-- The state of a run. -/
structure DsmemState where
  /-- The state of the barrier objects (GPUCore/PTXBar.lean); its instructions are not read. -/
  bar : PTXBar.BarState
  /-- The instructions each CTA has left. -/
  code : Nat → List DsmemOp
  /-- Whether each CTA has run an instruction. -/
  started : Nat → Bool

/-- The initial state of the program `P`: each CTA at the start of its instructions, and none
started. -/
def dsmemInit (P : DsmemProg) : DsmemState where
  bar := PTXBar.barInit ⟨[], P.par⟩
  code := fun a => P.code.getD a []
  started := fun _ => false

/-- **peerSmem**, PTX ISA 9.5 §2.2.2: "The executing CTA has to make sure that the shared memory of
the peer CTA exists before communicating with it via shared memory and the peer CTA hasn’t exited
before completing the shared memory operation." The CTA `a` accesses the shared memory of another
CTA `c` that has run no instruction (its shared memory does not exist) or has run all its
instructions and waits at no barrier (it has exited). -/
@[clause Registry.ptx_peer_smem]
def PeerGone (σ : DsmemState) (a c : Nat) : Prop :=
  (c != a && !(σ.started c && (!(σ.code c).isEmpty || σ.bar.blocked c))) = true

/-- `PeerGone` is decidable: it is an equality of Booleans. -/
instance (σ : DsmemState) (a c : Nat) : Decidable (PeerGone σ a c) := instDecidableEqBool _ _

/-- The CTA `a` of `P` runs the instruction `op` at `σ`: a barrier instruction as `PTXBar.barExec`
runs it, and an access to the shared memory of `c` faults with `PeerGone`. -/
def dsmemExec (P : DsmemProg) (σ : DsmemState) (a : Nat) : DsmemOp → Except Fault DsmemState
  | .bar op => (PTXBar.barExec ⟨[], P.par⟩ σ.bar a op).map fun bar => { σ with bar := bar }
  | .peer c => if PeerGone σ a c then .error .peerSmem else .ok σ

/-- One step of the CTA `a` of `P` at `σ`: `none` when `a` has no instruction left or is blocked
at a barrier (the step is skipped); otherwise `a` has started and its next instruction runs
(`dsmemExec`). -/
def dsmemStep (P : DsmemProg) (σ : DsmemState) (a : Nat) : Option (Except Fault DsmemState) :=
  match σ.code a with
  | [] => none
  | op :: rest =>
    if σ.bar.blocked a then none
    else some (dsmemExec P { σ with code := upd σ.code a rest, started := upd σ.started a true }
      a op)

/-- The schedule machine of the programs of the CTAs of a cluster (`Sched` of GPUCore/Fault.lean):
the initial state `dsmemInit`, the step `dsmemStep`, and no check at the end of a schedule. A
program's `AgentProg.Triggers` and `AgentProg.FaultFree` are those of this machine. -/
instance dsmemSched : Sched DsmemOp (PTXBar.Obj → Nat) DsmemState where
  start := dsmemInit
  next := dsmemStep


/-! ## Which programs trigger `peerSmem` (BUGS.md B119) -/

/-- An arrival at a CTA barrier, run as `PTXBar.ctaStep`, does not show `peerSmem`: its faults are
`barMisuse .overrun` and `barMisuse .redMix`. (The proofs of this section unfold the definitions
of the step by `change` and by the `rfl` lemmas below, so that no equation lemma of a definition
that reaches a clause is generated.) -/
private theorem ctaStep_ne_peerSmem (Q : PTXBar.BarProg) (τ : PTXBar.BarState) (a b : Nat)
    (isRed wait : Bool) : PTXBar.ctaStep Q τ a b isRed wait ≠ .error .peerSmem := by
  intro h
  have h' : (if PTXBar.Overrun τ a b then
      (Except.error (Fault.barMisuse .overrun) : Except Fault PTXBar.BarState)
    else if PTXBar.RedMix τ b isRed then Except.error (Fault.barMisuse .redMix)
    else Except.ok _) = Except.error Fault.peerSmem := h
  split at h'
  · cases h'
  · split at h' <;> cases h'

/-- A barrier instruction of GPUCore/PTXBar.lean, run as `PTXBar.barExec`, does not show
`peerSmem`: its faults are `barMisuse` and `mbarLag`. -/
private theorem barExec_ne_peerSmem (Q : PTXBar.BarProg) (τ : PTXBar.BarState) (a : Nat)
    (o : PTXBar.BarOp) : PTXBar.barExec Q τ a o ≠ .error .peerSmem := by
  intro h
  cases o with
  | arrive b => exact ctaStep_ne_peerSmem Q τ a b false false h
  | sync b => exact ctaStep_ne_peerSmem Q τ a b false true h
  | red b => exact ctaStep_ne_peerSmem Q τ a b true true h
  | clusterArrive =>
    have h' : (if PTXBar.ClusterTwice τ a then
        (Except.error (Fault.barMisuse .clusterTwice) : Except Fault PTXBar.BarState)
      else Except.ok (τ.arrive Q a .cluster)) = Except.error Fault.peerSmem := h
    split at h' <;> cases h'
  | clusterWait => cases h
  | mbarArrive m => cases h
  | mbarTest m e =>
    have h' : (if PTXBar.MbarLag τ m e then
        (Except.error Fault.mbarLag : Except Fault PTXBar.BarState)
      else Except.ok τ) = Except.error Fault.peerSmem := h
    split at h' <;> cases h'

/-- `dsmemExec` at a barrier instruction, by definition. -/
private theorem dsmemExec_bar (P : DsmemProg) (σ : DsmemState) (a : Nat) (o : PTXBar.BarOp) :
    dsmemExec P σ a (.bar o) =
      (PTXBar.barExec ⟨[], P.par⟩ σ.bar a o).map fun bar => { σ with bar := bar } := rfl

/-- `dsmemExec` at an access to the shared memory of `c`, by definition. -/
private theorem dsmemExec_peer (P : DsmemProg) (σ : DsmemState) (a c : Nat) :
    dsmemExec P σ a (.peer c) = if PeerGone σ a c then .error .peerSmem else .ok σ := rfl

/-- An access of a CTA to its own shared memory is not `PeerGone`. -/
private theorem not_peerGone_self (σ : DsmemState) (a : Nat) : ¬ PeerGone σ a a := by
  intro h
  change (a != a && _) = true at h
  simp at h

/-- An access of `a` to the shared memory of a CTA `c ≠ a` that has run no instruction is
`PeerGone`. -/
private theorem peerGone_of_unstarted {σ : DsmemState} {a c : Nat} (hc : c ≠ a)
    (hs : σ.started c = false) : PeerGone σ a c := by
  change (c != a && !(σ.started c && _)) = true
  simp [hc, hs]

/-- The step of a CTA `a` that is not blocked and whose instructions left are `op :: rest`: `op`
runs (`dsmemExec`) after `a`'s instructions left become `rest` and `a` has started. -/
private theorem dsmemStep_cons {P : DsmemProg} {σ : DsmemState} {a : Nat} {op : DsmemOp}
    {rest : List DsmemOp} (hσ : σ.code a = op :: rest) (hb : σ.bar.blocked a = false) :
    Sched.next P σ a =
      some (dsmemExec P { σ with code := upd σ.code a rest, started := upd σ.started a true }
        a op) := by
  change dsmemStep P σ a = _
  unfold dsmemStep
  rw [hσ]
  simp only [hb, Bool.false_eq_true, ↓reduceIte]

/-- A barrier instruction of a CTA, run as `dsmemExec` runs it, does not show `peerSmem`. -/
private theorem map_barExec_ne {α : Type} (g : PTXBar.BarState → α) (Q : PTXBar.BarProg)
    (τ : PTXBar.BarState) (a : Nat) (o : PTXBar.BarOp) :
    (PTXBar.barExec Q τ a o).map g ≠ .error .peerSmem := by
  cases h : PTXBar.barExec Q τ a o with
  | error e =>
    intro he
    cases he
    exact barExec_ne_peerSmem Q τ a o h
  | ok b => intro he; cases he

/-- An instruction that runs with no fault leaves the instructions of every CTA as they were. -/
private theorem dsmemExec_code {P : DsmemProg} {τ τ' : DsmemState} {a : Nat} {op : DsmemOp}
    (h : dsmemExec P τ a op = .ok τ') : τ'.code = τ.code := by
  cases op with
  | bar o =>
    rw [dsmemExec_bar] at h
    cases hx : PTXBar.barExec ⟨[], P.par⟩ τ.bar a o with
    | error e => rw [hx] at h; cases h
    | ok b => rw [hx] at h; cases h; rfl
  | peer c =>
    rw [dsmemExec_peer] at h
    split at h
    · cases h
    · cases h; rfl

/-- **`peerSmem` needs an access to another CTA's shared memory**, for every program `P` of the CTAs
of a cluster: when every access to shared memory among the instructions of every CTA
`a` of `P` is to `a`'s own, `P` does not trigger `peerSmem`. -/
@[stratum U]
theorem not_triggers_of_local {P : DsmemProg}
    (h : ∀ a c, DsmemOp.peer c ∈ P.code.getD a [] → c = a) : ¬ P.Triggers .peerSmem := by
  refine AgentProg.not_triggers_of_inv (fun σ : DsmemState => ∀ a c, .peer c ∈ σ.code a → c = a)
    h ?_ ?_ (fun _ _ e => by cases e)
  · intro σ a hl e
    change dsmemStep P σ a = _ at e
    unfold dsmemStep at e
    split at e
    · cases e
    · rename_i op rest hc
      split at e
      · cases e
      · cases op with
        | bar o => exact map_barExec_ne _ _ _ _ _ (Option.some.inj e)
        | peer c =>
          have hca : c = a := hl a c (by rw [hc]; exact List.mem_cons_self ..)
          rw [dsmemExec_peer] at e
          split at e
          · rename_i hg
            rw [hca] at hg
            exact not_peerGone_self _ _ hg
          · cases e
  · intro σ σ' a hl e
    change dsmemStep P σ a = _ at e
    unfold dsmemStep at e
    split at e
    · cases e
    · rename_i op rest hc
      split at e
      · cases e
      · have hcode : σ'.code = upd σ.code a rest := dsmemExec_code (Option.some.inj e)
        intro b c hb
        rw [hcode] at hb
        simp only [upd] at hb
        split at hb
        · rename_i hba
          rw [hba]
          exact hl a c (by rw [hc]; exact List.mem_cons_of_mem _ hb)
        · exact hl b c hb

/-- **`peerSmem` needs an access to another CTA's shared memory**, for every program `P` of the CTAs
of a cluster: when `P` triggers `peerSmem`, some CTA `a` of `P` has an access to the
shared memory of a CTA `c` other than itself among its instructions. -/
@[stratum U]
theorem peer_of_triggers {P : DsmemProg} (h : P.Triggers .peerSmem) :
    ∃ a c, DsmemOp.peer c ∈ P.code.getD a [] ∧ c ≠ a :=
  Classical.byContradiction fun hn =>
    not_triggers_of_local (fun a c hm => Decidable.byContradiction fun hc => hn ⟨a, c, hm, hc⟩) h

/-- The CTA `a`, alone, whose instructions left are `pre`, then an access to the shared memory of
`c ≠ a`, then `post`, with only accesses to shared memory in `pre`, while no other CTA has run an
instruction and `a` is not blocked, meets `peerSmem` along `m` steps of its own when
`pre.length + 1 ≤ m`. -/
private theorem dsmemRun_solo {P : DsmemProg} {a c : Nat} (hc : c ≠ a) (post : List DsmemOp) :
    ∀ (pre : List DsmemOp) (σ : DsmemState) (m : Nat), (∀ op ∈ pre, ∃ d, op = .peer d) →
      σ.code a = pre ++ .peer c :: post → (∀ d, d ≠ a → σ.started d = false) →
      σ.bar.blocked a = false → pre.length + 1 ≤ m →
      P.run σ (List.replicate m a) = some .peerSmem := by
  intro pre
  induction pre with
  | nil =>
    intro σ m _ hσ hs hb hm
    obtain ⟨m, rfl⟩ : ∃ m', m = m' + 1 := ⟨m - 1, by simp at hm; omega⟩
    rw [List.replicate_succ, AgentProg.run]
    have hg : Sched.next P σ a = some (.error .peerSmem) := by
      rw [dsmemStep_cons hσ hb, dsmemExec_peer]
      split
      · rfl
      · rename_i hn
        exact absurd (peerGone_of_unstarted hc (by simp [upd, hc, hs c hc])) hn
    rw [hg]
  | cons op pre ih =>
    intro σ m hp hσ hs hb hm
    obtain ⟨d, rfl⟩ := hp op (List.mem_cons_self ..)
    obtain ⟨m, rfl⟩ : ∃ m', m = m' + 1 := ⟨m - 1, by simp at hm; omega⟩
    rw [List.replicate_succ, AgentProg.run]
    by_cases hd : d = a
    · have hg : Sched.next P σ a =
          some (.ok { σ with code := upd σ.code a (pre ++ .peer c :: post)
                             started := upd σ.started a true }) := by
        rw [dsmemStep_cons hσ hb, dsmemExec_peer]
        split
        · rename_i hg
          rw [hd] at hg
          exact absurd hg (not_peerGone_self _ _)
        · rfl
      rw [hg]
      exact ih _ m (fun op h => hp op (List.mem_cons_of_mem _ h)) (by simp [upd])
        (fun e he => by simp [upd, he, hs e he]) hb (by simp at hm; omega)
    · have hg : Sched.next P σ a = some (.error .peerSmem) := by
        rw [dsmemStep_cons hσ hb, dsmemExec_peer]
        split
        · rfl
        · rename_i hn
          exact absurd (peerGone_of_unstarted hd (by simp [upd, hd, hs d hd])) hn
      rw [hg]

/-- **`peerSmem` from an access before any barrier instruction**, for every program `P` of the
CTAs of a cluster: when the instructions of a CTA `a` of `P` are `pre`, then an access
to the shared memory of a CTA `c` other than `a`, then `post`, and `pre` has accesses to shared
memory only (no barrier instruction), `P` triggers `peerSmem`, in the schedule that runs `a` alone:
an access of `a` to another CTA's shared memory runs before that CTA has run an instruction. -/
@[stratum U]
theorem triggers_of_peer_first {P : DsmemProg} {a c : Nat} {pre post : List DsmemOp}
    (ha : a < P.code.length) (hcode : P.code.getD a [] = pre ++ .peer c :: post) (hc : c ≠ a)
    (hpre : ∀ op ∈ pre, ∃ d, op = .peer d) : P.Triggers .peerSmem := by
  have hmem : P.code.getD a [] ∈ P.code := by
    rw [List.getD_eq_getElem?_getD, List.getElem?_eq_getElem ha]
    exact List.getElem_mem ha
  have hl := AgentProg.length_le_size hmem
  rw [hcode] at hl
  simp only [List.length_append, List.length_cons] at hl
  refine ⟨List.replicate P.size a, mem_schedules.mpr ⟨List.length_replicate, ?_⟩, ?_⟩
  · intro b hb
    rw [List.eq_of_mem_replicate hb]
    exact ha
  · exact dsmemRun_solo hc post pre _ _ hpre hcode (fun _ _ => rfl) rfl (by omega)

/-- **The CTAs that access other CTAs' shared memory**, for every program `P` of the CTAs of a
cluster with no barrier instruction: `P` triggers `peerSmem` exactly when some CTA of
`P` has an access to the shared memory of another CTA among its instructions. -/
@[stratum U]
theorem triggers_iff_peer {P : DsmemProg} (hp : ∀ t ∈ P.code, ∀ op ∈ t, ∃ d, op = .peer d) :
    P.Triggers .peerSmem ↔ ∃ a c, DsmemOp.peer c ∈ P.code.getD a [] ∧ c ≠ a := by
  refine ⟨peer_of_triggers, fun ⟨a, c, hm, hc⟩ => ?_⟩
  have ha : a < P.code.length := by
    refine Nat.lt_of_not_le fun hle => ?_
    rw [List.getD_eq_getElem?_getD, List.getElem?_eq_none hle] at hm
    cases hm
  have hmem : P.code.getD a [] ∈ P.code := by
    rw [List.getD_eq_getElem?_getD, List.getElem?_eq_getElem ha]
    exact List.getElem_mem ha
  obtain ⟨pre, post, hsplit⟩ := List.append_of_mem hm
  exact triggers_of_peer_first ha hsplit hc fun op h =>
    hp _ hmem op (by rw [hsplit]; exact List.mem_append_left _ h)

end GPUCore.PTXDsmem
