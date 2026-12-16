/-!
# Elect: the leader `elect.sync` elects, as a choice of the hardware

`elect.sync d|p, membermask` (PTX ISA 9.5, section 9.7.15.15): "elect.sync elects one predicated
active leader thread from among a set of threads specified by membermask. laneid of the elected
thread is returned in the 32-bit destination operand d"; "The predicate destination p is set to
True for the leader thread, and False for all other threads"; "Election of a leader thread happens
deterministically, i.e. the same leader thread is elected for the same membermask every time".
The section does not say which lane is elected, so this module takes the choice as a parameter: a
function `pick` from the member mask to a lane (a function, since the same mask elects the same
leader every time), which is valid at a mask and a set of lanes taking part when it picks one of
them (`Elect.Ok`). A statement for every valid `pick` is one for every hardware that meets the
section.

Definitions: `Elect.res pick m j`, the result lane `j` resumes with at member mask `m` (the
leader's lane id and whether `j` is the leader, the `{i32, i1}` of `llvm.nvvm.elect.sync`);
`Elect.Ok pick m ls`, that `pick` elects at `m` one of the lanes `ls`; `Elect.low`, the lowest lane
of the mask, one valid choice.

Proved: `Elect.res_fst` (every lane gets the same lane id) and `Elect.leader_unique` (for every
valid choice, every mask and every list of distinct lanes taking part, exactly one of them, the
leader, gets True); `Elect.low_ok` (the lowest lane of a nonzero mask is a valid choice when the
lanes taking part are the mask's lanes below 32, `Elect.lanes`, which are distinct,
`Elect.lanes_nodup`). They cover every valid choice and
every mask, not one example.

Limits: the grid does not run this model yet: `MojoProof.Sem.warpRes` (MojoProof/Sem/Grid.lean)
answers `elect.sync` unsupported, so no theorem about a kernel rests on it; which lanes are active
(not exited) at the call is the caller's `ls`.
-/

namespace MojoProof.Sem.Elect

/-- The result lane `j` resumes with at `elect.sync` with member mask `m`, the leader being
`pick m`: the leader's lane id, and whether `j` is the leader. -/
def res (pick : Nat → Nat) (m j : Nat) : Nat × Bool := (pick m, pick m == j)

/-- The choice `pick` elects at member mask `m` one of the lanes `ls` taking part. -/
def Ok (pick : Nat → Nat) (m : Nat) (ls : List Nat) : Prop := pick m ∈ ls

/-- The lanes of member mask `m`: the lanes below 32 whose bit is set. -/
def lanes (m : Nat) : List Nat := (List.range 32).filter m.testBit

/-- The lowest lane of member mask `m` (32 at a mask with no lane below 32). -/
def low (m : Nat) : Nat := ((lanes m).head?).getD 32

/-- **Every lane gets the leader's lane id**, for every choice, mask and lane. -/
theorem res_fst (pick : Nat → Nat) (m j : Nat) : (res pick m j).1 = pick m := rfl

/-- **Exactly one lane is the leader**, for every valid choice `pick`, every mask `m` and every
list `ls` of distinct lanes taking part: the lanes that get True are the leader alone. -/
theorem leader_unique {pick : Nat → Nat} {m : Nat} {ls : List Nat} (hd : ls.Nodup)
    (h : Ok pick m ls) : ls.filter (fun j => (res pick m j).2) = [pick m] := by
  induction ls with
  | nil => cases h
  | cons a ls ih =>
    rw [List.nodup_cons] at hd
    simp only [res, List.filter_cons]
    by_cases ha : pick m = a
    · subst ha
      have : ls.filter (fun j => pick m == j) = [] :=
        List.filter_eq_nil_iff.2 fun j hj => by
          simp only [beq_iff_eq]; exact fun e => hd.1 (e ▸ hj)
      simp [this]
    · have h' : Ok pick m ls := by
        unfold Ok at h; simp only [List.mem_cons] at h; exact h.resolve_left ha
      simpa [ha, res] using ih hd.2 h'

/-- **The lowest lane is a valid choice**, for every mask with a lane below 32, when the lanes
taking part are the mask's lanes. -/
theorem low_ok {m : Nat} (h : lanes m ≠ []) : Ok low m (lanes m) := by
  unfold Ok low
  cases hl : lanes m with
  | nil => exact absurd hl h
  | cons a l => simp

/-- The mask's lanes are distinct. -/
theorem lanes_nodup (m : Nat) : (lanes m).Nodup := (List.nodup_range).filter _

end MojoProof.Sem.Elect
