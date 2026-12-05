import MojoProofTest.Core.Race
import MojoProof.Core.RaceKey

/-!
# The race check by access and range of keys on traces

`MojoProof.Core.racyByKey` against `MojoProof.Core.racy` on short traces of the toy machine
(MojoProofTest/Core/Toy.lean), each built at a size `n` and checked at `n = 3` and `n = 7` by
evaluation (`#guard`), and two by the kernel (`decide +kernel`). `MojoProof.Core.racyByKey_eq` proves
the two equal on every machine and trace; these tests show the equality's two sides on the cases
the check's walk depends on, on four machines:

* `toy`, whose bytes all have the number `0` (the default `MojoProof.Core.Sig.key`): every range is
  `(0, 0)` and every entry is checked against every later one;
* `keyed`, numbered `100·b + i` at byte `i ≥ 0` of buffer `b`: an access's range is its bytes';
* `aliased` (its buffers placed at the same bytes, no `MojoProof.Core.PlaceInj` law, so two accesses
  share a byte by their bytes, `MojoProof.Core.Sig.share`) with the default numbering;
* `scrambled`, `aliased` numbered `5·i mod 7` at offset `i ≥ 0`: the least and the largest
  numbers of an access are not those of its first and last bytes, and ranges meet where no byte
  is shared.

The traces (`traces`): a shared byte and the mutant off by one byte, two reads and one write,
the exemption of two unused-result updates and its mutant, program order, two buffers, a
rendezvous, a chain of hand-overs and its broken mutant, a fence that orders a write and a read
through two proxies and the reversed fence (a race across a fence), a fence by another thread on
the path, two accesses of one range at different widths (a write of `n` bytes and another
thread's read of its last byte, or of the next byte), and `n` one-byte writes in decreasing order
of offset with a read of all of them, or of the byte after them. `verdicts` is `racy`'s answer on
each, so the list has races and race-free traces at each size from 3 to 15.

The mutants (`racyWith`, the check with other bounds for its walk): each entry checked against
no later entry accepts the race of the shared byte; each entry checked only against the entries
that start where it starts accepts the race of the two widths on `keyed`. The walk of the clocks
and fences (`MojoProof.Core.Scan.ticks`) with a step that skips a fence (`racyNoFence`) accepts the race
the fence through two proxies orders.

`MojoProof.Core.kept` on `keyed`, where the ranges of its entries are their bytes' (on `toy` every
range is `(0, 0)` and every pair of entries has its bytes compared): a frozen read of bytes `0` to
`n - 1` of buffer `0` is kept by a write of byte `n` or of byte `0` of buffer `1`, and broken by a
write of its first byte or of its last, after it or before it. The mutants (`keptWith`, the check
with another test of the two ranges) whose test is strict at one end keep the frozen read that a
write of its first byte, or of its last, breaks.
-/

open MojoProof.Core MojoProofTest.Core.Toy MojoProofTest.Core.Race

namespace MojoProofTest.Core.RaceKey

/-- The toy machine with byte `i ≥ 0` of buffer `b` numbered `100·b + i`, one test machine: the
bytes of an access of fewer than 100 bytes have consecutive numbers. -/
def keyed : Sig := { toy with key := fun l => 100 * l.1 + l.2.toNat }

/-- The toy machine whose buffers alias (`aliased`), with byte `i ≥ 0` numbered `5·i mod 7`, one
test machine: the numbers of consecutive bytes are not in order. -/
def scrambled : Sig := { aliased with key := fun l => 5 * l.2.toNat % 7 }

/-- The traces of the tests at size `n` (the module's docstring lists them in order), one test
family of the toy machine's events. -/
def traces (n : Nat) : List (List Ev) :=
  [[w 0 0 n, w 1 n n], [w 0 0 n, w 1 (n - 1 : Nat) n],
   [r 0 0 n, r 1 0 n], [r 0 0 n, w 1 0 n],
   [acc 0 0 0 n (.rmw ()) false, acc 1 0 0 n (.rmw ()) false],
   [acc 0 0 0 n (.rmw ()) false, acc 1 0 0 n (.rmwRet ()) false],
   [w n 0 n, r 2 n n, w n 0 n], [w n 0 n, r 2 n n, w 1 0 n],
   twoBufs n,
   [w 0 0 n, syncOf (List.range n), r (n - 1) 0 n],
   [w 0 0 n, syncOf (List.range (n - 1)), r (n - 1) 0 n],
   chain false n, chain true n,
   [w 0 0 n false, fen 0 false true, r 0 0 n true], [w 0 0 n false, fen 0 true false, r 0 0 n true],
   [w 0 0 n false, syncOf (List.range n), fen (n - 1) false true, r (n - 1) 0 n true],
   [w 0 0 n, r 1 (n - 1 : Nat) 1], [w 0 0 n, r 1 n 1],
   (List.range n).map (fun t => w t (n - 1 - t : Nat) 1) ++ [r n 0 n],
   (List.range n).map (fun t => w t (n - 1 - t : Nat) 1) ++ [r n n 1]]

/-- `MojoProof.Core.racy toy` on each trace of `traces n`, in order, at each size `n` from 3 to 15
(the guard below checks each): `true` where the trace has a race. Not at `n = 2`: the phase
`chain true` breaks, `n / 2 = 1`, is no phase of the chain's one hand-over (phase 0), so
`chain true 2` is `chain false 2`, race-free (the second guard). -/
def verdicts : List Bool :=
  [false, true, false, true, false, true, false, true, false, false, true, false, true, false, true,
   false, true, false, true, false]

-- the races and the race-free traces, at the sizes 3 to 15 (`twoBufs` races on `aliased` only)
#guard (List.range 13).all fun i => (traces (i + 3)).map (racy toy) == verdicts
#guard chain true 2 == chain false 2 && !racy toy (chain true 2)

-- the check by access and range of keys is the race check on every trace, at the four machines
#guard [3, 7].all fun n => (traces n).all fun tr => racyByKey toy tr == racy toy tr
#guard [3, 7].all fun n => (traces n).all fun tr => racyByKey keyed tr == racy keyed tr
#guard [3, 7].all fun n => (traces n).all fun tr => racyByKey aliased tr == racy aliased tr
#guard [3, 7].all fun n => (traces n).all fun tr => racyByKey scrambled tr == racy scrambled tr

-- `keyed` numbers bytes apart, `scrambled` not in order: the ranges of the two widths' accesses
#guard keyRange keyed (Access.locs keyed ⟨.thread (0 : Nat), (0 : Nat), 0, 7, .write, false⟩) ==
  (0, 6)
#guard keyRange keyed (Access.locs keyed ⟨.thread (1 : Nat), (0 : Nat), 7, 1, .read, false⟩) ==
  (7, 7)
#guard keyRange scrambled (Access.locs scrambled ⟨.thread (0 : Nat), (0 : Nat), 0, 3, .write, false⟩) ==
  (0, 5)

/-- The race check by access and range of keys with the bounds `lo` and `hi` of its walk
(`MojoProof.Core.rangeAny`) in place of the range's start and end, for every machine and trace: the
entries sorted by the range's start as in `MojoProof.Core.racyByKey`, which is the check at `lo := (·.1.1)`
and `hi := (·.1.2)` (the `example` below). A test definition for the mutants. -/
def racyWith (M : Sig) (lo hi : (Nat × Nat) × (Nat × M.Access × List M.Loc × Nat) → Nat)
    (tr : List M.Event) : Bool :=
  rangeAny lo hi (fun e e' => (Scan.ticks tr 0 ⟨[], [], [], [], [], false⟩).pairRaces e.2 e'.2)
    (keySort (fun e => e.1.1)
      ((Scan.accesses tr 0 ⟨[], [], [], [], [], false⟩).map fun x => (keyRange M x.2.2.1, x)))

example (M : Sig) : racyWith M (·.1.1) (·.1.2) = racyByKey M := rfl

/-- The walk of the clocks and fences (`MojoProof.Core.Scan.ticks`) with the mutant step that skips a
fence (no clock and no fence kept for it), a test definition. -/
def ticksNoFence (M : Sig) : List M.Event → Nat → Scan M → Scan M
  | [], _, s => s
  | e :: es, j, s => ticksNoFence M es (j + 1) (match e with
    | .fence _ _ _ => s
    | _ => s.tick j e)

/-- The race check by access and range of keys against the fences of `ticksNoFence`, the mutant,
for every machine and trace: `MojoProof.Core.racyByKey` with its one walk of the fences replaced. -/
def racyNoFence (M : Sig) (tr : List M.Event) : Bool :=
  rangeAny (fun e : (Nat × Nat) × (Nat × M.Access × List M.Loc × Nat) => e.1.1) (fun e => e.1.2)
    (fun e e' => (ticksNoFence M tr 0 ⟨[], [], [], [], [], false⟩).pairRaces e.2 e'.2)
    (keySort (fun e => e.1.1)
      ((Scan.accesses tr 0 ⟨[], [], [], [], [], false⟩).map fun x => (keyRange M x.2.2.1, x)))

-- the walk of the clocks and fences keeps the fence that orders the write and the read through
-- two proxies; the mutant that skips it accepts a race there, at both sizes
#guard [3, 7].all fun n =>
  !racyByKey toy [w 0 0 n false, fen 0 false true, r 0 0 n true] &&
    racyNoFence toy [w 0 0 n false, fen 0 false true, r 0 0 n true]
-- the walk keeps no access and checks no pair: its state's lists of accesses stay empty
#guard [3, 7].all fun n => (traces n).all fun tr =>
  let s := Scan.ticks tr 0 (⟨[], [], [], [], [], false⟩ : Scan toy)
  s.writes.isEmpty && s.reads.isEmpty && !s.racy

-- the mutant that checks each entry against no later entry accepts the race of the shared byte
#guard [3, 7].all fun n =>
  racy keyed [w 0 0 n, w 1 (n - 1 : Nat) n] &&
    !racyWith keyed (fun _ => 1) (fun _ => 0) [w 0 0 n, w 1 (n - 1 : Nat) n]
-- the mutant that checks each entry only against the entries that start where it starts accepts
-- the race of the two widths on `keyed`, whose ranges start apart
#guard [3, 7].all fun n =>
  racy keyed [w 0 0 n, r 1 (n - 1 : Nat) 1] &&
    !racyWith keyed (·.1.1) (·.1.1) [w 0 0 n, r 1 (n - 1 : Nat) 1]

/-- One test machine (`keyed`), by the kernel: the check by access and range of keys finds the
race of the two widths at size 7 and passes the read of the next byte. -/
theorem keyed_widths : racyByKey keyed [w 0 0 7, r 1 6 1] = true ∧
    racyByKey keyed [w 0 0 7, r 1 7 1] = false :=
  ⟨by decide +kernel, by decide +kernel⟩

/-- The check of `MojoProof.Core.kept` with the test `meet` of an entry written's range and a frozen
entry's range in place of the test that the two ranges meet, for every machine and trace: the
entries of `MojoProof.Core.keptFrom` with no bytes before the trace, which is `kept` at the test
that the ranges meet (the `example` below). A test definition for the mutants. -/
def keptWith (M : Sig) (meet : Nat × Nat → Nat × Nat → Bool) (tr : List M.Event) : Bool :=
  let ent := fun L : List M.Loc => (((L.map M.key).min?.getD 0, (L.map M.key).max?.getD 0), L)
  let ws := (([] : List M.Loc) :: tr.filterMap fun e => e.access?.bind fun a =>
    if a.kind.writes then some (a.locs M) else none).map ent
  let fs := (([] : List M.Loc) :: tr.filterMap fun e => e.access?.bind fun a =>
    if a.kind = .frozen then some (a.locs M) else none).map ent
  ws.all fun w => fs.all fun f => !(meet w.1 f.1 && w.2.any fun l => decide (l ∈ f.2))

example (M : Sig) :
    keptWith M (fun w f => decide (f.1 ≤ w.2) && decide (w.1 ≤ f.2)) = kept M := rfl

-- on `keyed` the frozen read of bytes `0` to `n - 1` is kept by a write of byte `n` or of byte `0`
-- of buffer `1` (ranges apart), and broken by a write of its first or its last byte (ranges that
-- meet at one end), after the read or before it
#guard [3, 7].all fun n =>
  let fr := acc 0 0 0 n .frozen false
  kept keyed [fr, w 1 n 1] && kept keyed [fr, acc 1 1 0 1 .write false] &&
    !kept keyed [fr, w 1 0 1] && !kept keyed [fr, w 1 (n - 1 : Nat) 1] &&
    !kept keyed [w 1 (n - 1 : Nat) 1, fr]
-- the mutants whose test of the ranges is strict at one end keep the frozen read that a write of
-- its first byte, or of its last, breaks
#guard [3, 7].all fun n =>
  let fr := acc 0 0 0 n .frozen false
  keptWith keyed (fun w f => decide (f.1 < w.2) && decide (w.1 ≤ f.2)) [fr, w 1 0 1] &&
    keptWith keyed (fun w f => decide (f.1 ≤ w.2) && decide (w.1 < f.2)) [fr, w 1 (n - 1 : Nat) 1]

end MojoProofTest.Core.RaceKey
