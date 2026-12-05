import MojoProof.Core.Race
import Mathlib.Data.List.TakeWhile

/-!
# The race check by access and range of keys, on every machine

`racyByKey` decides what `racy` decides, on every machine and trace (`racyByKey_eq`), comparing only
the accesses whose ranges of byte numbers (`Sig.key`) meet. It walks the trace once by the pass's
clocks and fences alone (`Scan.tick`, the clocks and fences of `scan`'s step, `Scan.ticks_walk`) and
keeps each access with its position, its bytes and its clock (`Scan.accesses`), checking no pair and
keeping no list of accesses in the walk's state; then it gives each access one entry, with the least
and the largest number of its bytes (`keyRange`), sorts the entries by the least (`keySort`) and
checks each entry against the next entries whose least number is at most its largest (`rangeAny`):
one of the two accesses writes and the test of `scan` at the later one's clock (`Scan.races`) holds,
against the fences of the whole trace (`Scan.Inv.any_fences`: a fence in a clock is one before it),
from one more walk of the clocks and fences (`Scan.ticks`). Two accesses that share a byte both have
its number in their ranges, so the later of their entries starts at most where the earlier ends.
With `A` accesses it sorts `A` entries (about `A·log A` comparisons of numbers) and checks the pairs
of entries whose ranges meet: none when the ranges are apart, all pairs when every byte has the same
number (the default `Sig.key`).
-/

namespace MojoProof.Core

variable (S : Sig)

section range

variable {α : Type} (lo hi : α → Nat)

/-- Whether test `t` holds of two elements of list `l`, `x` before `y`, with `lo y ≤ hi x`, for
every bounds, test and list sorted by `lo` (`rangeAny_iff`): each element `x` is tested only
against the next elements whose `lo` is at most its `hi` (`List.takeWhile`). -/
def rangeAny (t : α → α → Bool) : List α → Bool
  | [] => false
  | x :: xs => (xs.takeWhile fun y => lo y ≤ hi x).any (t x) || rangeAny t xs

/-- `rangeAny` finds two elements of a list sorted by `lo`, the first `x` before the second `y` (a
sublist `[x, y]`), with `lo y ≤ hi x` and that pass the test, for every bounds, test and sorted
list. -/
theorem rangeAny_iff (t : α → α → Bool) :
    ∀ {l : List α}, l.Pairwise (fun a b => lo a ≤ lo b) →
      (rangeAny lo hi t l = true ↔ ∃ x y, List.Sublist [x, y] l ∧ lo y ≤ hi x ∧ t x y = true)
  | [], _ => by simp [rangeAny]
  | x :: xs, h => by
    rw [List.pairwise_cons] at h
    simp only [rangeAny, Bool.or_eq_true, List.any_eq_true, rangeAny_iff t h.2]
    constructor
    · rintro (⟨y, hy, ht⟩ | ⟨a, b, hab, hk, ht⟩)
      · have hy' := (List.takeWhile_sublist _).subset hy
        have hle : lo y ≤ hi x := by simpa using List.mem_takeWhile_imp hy
        exact ⟨x, y, List.cons_sublist_cons.2 (List.singleton_sublist.2 hy'), hle, ht⟩
      · exact ⟨a, b, hab.cons x, hk, ht⟩
    · rintro ⟨a, b, hab, hk, ht⟩
      rcases List.sublist_cons_iff.1 hab with hab | ⟨r, hr, hb⟩
      · exact .inr ⟨a, b, hab, hk, ht⟩
      · obtain ⟨rfl, rfl⟩ := List.cons_eq_cons.1 hr
        have hb' := List.singleton_sublist.1 hb
        exact .inl ⟨b, (mem_takeWhile_key lo hk h.2).2 hb', ht⟩

/-- Two different elements of a list come in one order or the other (a sublist `[x, y]` or
`[y, x]`), for every list. -/
theorem sublist_pair {x y : α} (hxy : x ≠ y) :
    ∀ {l : List α}, x ∈ l → y ∈ l → List.Sublist [x, y] l ∨ List.Sublist [y, x] l
  | [], hx, _ => by simp at hx
  | z :: zs, hx, hy => by
    rcases List.mem_cons.1 hx with rfl | hx' <;> rcases List.mem_cons.1 hy with rfl | hy'
    · exact absurd rfl hxy
    · exact .inl (List.cons_sublist_cons.2 (List.singleton_sublist.2 hy'))
    · exact .inr (List.cons_sublist_cons.2 (List.singleton_sublist.2 hx'))
    · exact (sublist_pair hxy hx' hy').imp (·.cons z) (·.cons z)

end range

/-- The range of the numbers (`Sig.key`) of the bytes `L` of machine `S`, for every machine and
list of bytes: the least and the largest (`List.min?`, `List.max?`), `(0, 0)` when `L` is empty;
every byte of `L` has its number in it (`keyRange_le`). -/
def keyRange (L : List S.Loc) : Nat × Nat :=
  ((L.map S.key).min?.getD 0, (L.map S.key).max?.getD 0)

/-- Every byte of `L` has its number (`Sig.key`) in the range of `L`'s numbers (`keyRange`), for
every machine, list of bytes and byte of it. -/
theorem keyRange_le {L : List S.Loc} {l : S.Loc} (h : l ∈ L) :
    (keyRange S L).1 ≤ S.key l ∧ S.key l ≤ (keyRange S L).2 :=
  ⟨List.min?_getD_le_of_mem (List.mem_map_of_mem h),
    List.le_max?_getD_of_mem (List.mem_map_of_mem h)⟩

section Pass

variable {S}

/-- One step of the pass's clocks and fences, at event `e` at position `j`, after state `s`, for
every machine: the clocks of `e`'s agents, of the phase a release joins and the fences, as
`Scan.push` gives them (`Scan.tick_push`), with the accesses kept and the race flag left as they
are: no access is checked against the earlier ones. -/
def Scan.tick (s : Scan S) (j : Nat) (e : S.Event) : Scan S :=
  let c := s.clock j e
  let cur := e.agents.foldl (fun l b => addClock l b c) s.cur
  match e with
  | .rel _ o ph => { s with cur := cur, rel := addClock s.rel (o, ph) c }
  | .fence _ p q => { s with cur := cur, fences := (j, p, q, c) :: s.fences }
  | _ => { s with cur := cur }

/-- The walk of the events `es` from position `j` on, from state `s`, by the clocks and fences
alone (`Scan.tick`), for every machine. -/
def Scan.ticks : List S.Event → Nat → Scan S → Scan S
  | [], _, s => s
  | e :: es, j, s => Scan.ticks es (j + 1) (s.tick j e)

/-- The clock of an event depends only on the clocks of the agents and of the phases, for every
machine, two states with the same, position and event. -/
theorem Scan.clock_congr {s t : Scan S} (h1 : s.cur = t.cur) (h2 : s.rel = t.rel) (j : Nat)
    (e : S.Event) : s.clock j e = t.clock j e := by
  cases e <;> simp only [Scan.clock, Scan.acqClock, h1, h2]

/-- A step of the clocks and fences alone (`Scan.tick`) gives the clocks and fences of a step of
the pass (`Scan.push`), for every machine, two states with the same clocks and fences, position
and event. -/
theorem Scan.tick_push {s t : Scan S} (h1 : s.cur = t.cur) (h2 : s.rel = t.rel)
    (h3 : s.fences = t.fences) (j : Nat) (e : S.Event) :
    (s.tick j e).cur = (t.push j e).cur ∧ (s.tick j e).rel = (t.push j e).rel ∧
      (s.tick j e).fences = (t.push j e).fences := by
  have hc := Scan.clock_congr h1 h2 j e
  cases e with
  | access b =>
    cases hw : b.kind.writes <;> simp only [Scan.tick, Scan.push, hw, hc, h1, h2, h3, and_self]
  | _ => simp only [Scan.tick, Scan.push, hc, h1, h2, h3, and_self]

/-- The walk by the clocks and fences alone (`Scan.ticks`) gives the clocks and fences of the
pass's walk (`Scan.walk`), for every machine, events, position and two states with the same
clocks and fences. -/
theorem Scan.ticks_walk : ∀ (es : List S.Event) (j : Nat) {s t : Scan S}, s.cur = t.cur →
    s.rel = t.rel → s.fences = t.fences →
      (Scan.ticks es j s).cur = (Scan.walk es j t).cur ∧
        (Scan.ticks es j s).rel = (Scan.walk es j t).rel ∧
        (Scan.ticks es j s).fences = (Scan.walk es j t).fences
  | [], _, _, _, h1, h2, h3 => ⟨h1, h2, h3⟩
  | e :: es, j, _, _, h1, h2, h3 => by
    obtain ⟨g1, g2, g3⟩ := Scan.tick_push h1 h2 h3 j e
    exact Scan.ticks_walk es (j + 1) g1 g2 g3

/-- The accesses of the events `es` from position `j` on, after the state `s` of the pass, each
with its position, its bytes (`Access.locs`) and its clock (`Scan.clock`), for every machine: the
walk of the clocks and fences alone (`Scan.ticks`), keeping each access's clock and checking no
pair. -/
def Scan.accesses : List S.Event → Nat → Scan S → List (Nat × S.Access × List S.Loc × Nat)
  | [], _, _ => []
  | e :: es, j, s =>
    match e with
    | .access b => (j, b, b.locs S, s.clock j e) :: Scan.accesses es (j + 1) (s.tick j e)
    | _ => Scan.accesses es (j + 1) (s.tick j e)

/-- The entries of `Scan.accesses` are the accesses of the events, each with its position, its
bytes and its clock after the walk of the events before it, for every machine, events, position
and state. -/
theorem Scan.mem_accesses {k : Nat} {b : S.Access} {L : List S.Loc} {c : Nat} :
    ∀ (es : List S.Event) (j : Nat) (s : Scan S), (k, b, L, c) ∈ Scan.accesses es j s ↔
      ∃ i, k = j + i ∧ es[i]? = some (.access b) ∧ L = b.locs S ∧
        c = (Scan.ticks (es.take i) j s).clock (j + i) (.access b)
  | [], j, s => by simp [Scan.accesses]
  | e :: es, j, s => by
    have hr : (k, b, L, c) ∈ Scan.accesses (e :: es) j s ↔
        (e = .access b ∧ k = j ∧ L = b.locs S ∧ c = s.clock j e) ∨
          (k, b, L, c) ∈ Scan.accesses es (j + 1) (s.tick j e) := by
      cases e
      case access b' =>
        simp only [Scan.accesses, List.mem_cons, Prod.mk.injEq, Event.access.injEq]
        constructor
        · rintro (⟨rfl, rfl, rfl, rfl⟩ | h)
          · exact .inl ⟨rfl, rfl, rfl, rfl⟩
          · exact .inr h
        · rintro (⟨rfl, rfl, rfl, rfl⟩ | h)
          · exact .inl ⟨rfl, rfl, rfl, rfl⟩
          · exact .inr h
      all_goals simp [Scan.accesses]
    rw [hr, Scan.mem_accesses es (j + 1) (s.tick j e)]
    constructor
    · rintro (⟨rfl, rfl, rfl, rfl⟩ | ⟨i, rfl, h2, rfl, rfl⟩)
      · exact ⟨0, rfl, rfl, rfl, by simp [Scan.ticks]⟩
      · refine ⟨i + 1, by omega, by simpa using h2, rfl, ?_⟩
        simp only [List.take_succ_cons, Scan.ticks]
        congr 1
        omega
    · rintro ⟨(_ | i), rfl, h2, rfl, rfl⟩
      · simp only [List.getElem?_cons_zero, Option.some.injEq] at h2
        subst h2
        exact .inl ⟨rfl, rfl, rfl, by simp [Scan.ticks]⟩
      · refine .inr ⟨i, by omega, by simpa using h2, rfl, ?_⟩
        simp only [List.take_succ_cons, Scan.ticks]
        congr 1
        omega

/-- The accesses of trace `tr` as `racyByKey` keeps them (`Scan.accesses` from position `0` and
no clocks), for every machine and trace: each access, at its position `k`, with its bytes and its
clock after the pass over the positions before it (`scan S tr k`). -/
theorem Scan.mem_accesses_zero {tr : List S.Event} {k : Nat} {b : S.Access} {L : List S.Loc}
    {c : Nat} : (k, b, L, c) ∈ Scan.accesses tr 0 ⟨[], [], [], [], [], false⟩ ↔
      tr[k]? = some (.access b) ∧ L = b.locs S ∧ c = (scan S tr k).clock k (.access b) := by
  rw [Scan.mem_accesses]
  have hk : (Scan.ticks (tr.take k) 0 ⟨[], [], [], [], [], false⟩).clock k (.access b) =
      (scan S tr k).clock k (.access b) := by
    obtain ⟨h1, h2, -⟩ := Scan.ticks_walk (tr.take k) 0 (s := ⟨[], [], [], [], [], false⟩)
      (t := ⟨[], [], [], [], [], false⟩) rfl rfl rfl
    exact Scan.clock_congr h1 h2 k _
  constructor
  · rintro ⟨i, rfl, h2, h3, h4⟩
    simp only [Nat.zero_add] at h2 h4 hk ⊢
    exact ⟨h2, h3, h4.trans hk⟩
  · rintro ⟨h2, h3, h4⟩
    exact ⟨k, (Nat.zero_add k).symm, h2, h3, by rw [Nat.zero_add]; exact h4.trans hk.symm⟩

/-- In a state of the pass right for the positions below `K` (`Scan.Inv`), the search of the
fences (`Scan.races`' second test) from an access through proxy `p` at position `i` to an access
through proxy `q` at a position `j ≤ K` that is not a fence, with a clock `c` of `j`'s bits
(`Scan.Inv.testBit_clock`), finds a fence exactly when the trace has one from `p` to `q` after
`i` and before `j` in happens-before, for every machine, trace and `K`: so every state right for
a `K` at least `j` gives the same test. -/
theorem Scan.Inv.any_fences {tr : List S.Event} {K j : Nat} {s : Scan S} (hs : s.Inv tr K)
    (hj : j ≤ K) {c : Nat} (hc : ∀ k, c.testBit k = true ↔ k = j ∨ HB S tr k j)
    (hjf : ∀ w p q, tr[j]? ≠ some (.fence w p q)) (i : Nat) (p q : S.Proxy) :
    (s.fences.any fun f => decide (f.2.1 = p) && decide (f.2.2.1 = q) && decide (i < f.1) &&
        f.2.2.2.testBit i && c.testBit f.1) = true ↔
      ∃ k w, tr[k]? = some (.fence w p q) ∧ i < k ∧ HB S tr i k ∧ HB S tr k j := by
  simp only [List.any_eq_true, Bool.and_eq_true, decide_eq_true_eq]
  constructor
  · rintro ⟨f, hf, ⟨⟨⟨hp, hq⟩, hik⟩, hci⟩, hcj⟩
    obtain ⟨-, ⟨w, hw⟩, hcf⟩ := hs.fences f hf
    rw [hp, hq] at hw
    refine ⟨f.1, w, hw, hik, ((hcf i).1 hci).resolve_left (Nat.ne_of_lt hik), ?_⟩
    rcases (hc f.1).1 hcj with he | he
    · exact absurd (he ▸ hw) (hjf w p q)
    · exact he
  · rintro ⟨k, w, hw, hik, hik', hkj⟩
    obtain ⟨c', hm⟩ := hs.fences' k w p q (Nat.lt_of_lt_of_le (HB.lt S hkj).1 hj) hw
    obtain ⟨-, -, hcf⟩ := hs.fences _ hm
    exact ⟨_, hm, ⟨⟨⟨rfl, rfl⟩, hik⟩, (hcf i).2 (.inr hik')⟩, (hc k).2 (.inr hkj)⟩

/-- The test of two accesses kept with their positions, bytes and clocks (`Scan.accesses`), for
every machine, against the fences of state `s`: one of them writes and `Scan.races` holds of the
earlier one against the later one, at the later one's clock; false at one position. -/
def Scan.pairRaces (s : Scan S) (x y : Nat × S.Access × List S.Loc × Nat) : Bool :=
  (x.2.1.kind.writes || y.2.1.kind.writes) &&
    if x.1 < y.1 then s.races y.2.2.2 y.2.1 y.2.2.1 (x.1, x.2.1, x.2.2.1)
    else decide (y.1 < x.1) && s.races x.2.2.2 x.2.1 x.2.2.1 (y.1, y.2.1, y.2.2.1)

/-- The test of two accesses kept by `Scan.accesses` depends only on the fences of the state, for
every machine, two states with the same fences and two entries. -/
theorem Scan.pairRaces_congr {s t : Scan S} (h : s.fences = t.fences)
    (x y : Nat × S.Access × List S.Loc × Nat) : s.pairRaces x y = t.pairRaces x y := by
  simp only [Scan.pairRaces, Scan.races, h]

/-- On the accesses `a` and `b` of trace `tr` at positions `i < j`, as `Scan.accesses` keeps
them, the test `Scan.pairRaces` against the fences of a state right for a `K` at least `j`, in
either order of the two, holds exactly when `racePair` holds at `i` and `j`, for every machine and
trace. -/
theorem Scan.Inv.pairRaces_iff {tr : List S.Event} {K : Nat} {s : Scan S} (hs : s.Inv tr K)
    {i j : Nat} {a b : S.Access} (ha : tr[i]? = some (.access a))
    (hb : tr[j]? = some (.access b)) (hij : i < j) (hK : j ≤ K) :
    (s.pairRaces (i, a, a.locs S, (scan S tr i).clock i (.access a))
        (j, b, b.locs S, (scan S tr j).clock j (.access b)) = true ↔
        racePair S tr i j = true) ∧
      (s.pairRaces (j, b, b.locs S, (scan S tr j).clock j (.access b))
        (i, a, a.locs S, (scan S tr i).clock i (.access a)) = true ↔
        racePair S tr i j = true) := by
  have hj := scan_inv tr j
  have hc := hj.testBit_clock hb
  have hjf : ∀ w p q, tr[j]? ≠ some (.fence w p q) := by simp [hb]
  -- the fences of `s` give the test that those of the pass at `j` give
  have hraces : s.races ((scan S tr j).clock j (.access b)) b (b.locs S) (i, a, a.locs S) =
      (scan S tr j).races ((scan S tr j).clock j (.access b)) b (b.locs S) (i, a, a.locs S) := by
    simp only [Scan.races]
    rw [Bool.eq_iff_iff.2 ((hs.any_fences hK hc hjf i a.proxy b.proxy).trans
      (hj.any_fences (Nat.le_refl j) hc hjf i a.proxy b.proxy).symm)]
  have hno : (a.kind.writes || b.kind.writes) = false → racePair S tr i j = false := by
    intro hw
    cases h : racePair S tr i j
    · rfl
    · obtain ⟨a', b', ha', hb', hcf, -⟩ := (racePair_iff S).1 h
      rw [ha] at ha'
      rw [hb] at hb'
      cases ha'
      cases hb'
      simp [Access.conflict, hw] at hcf
  have hlt : ¬ j < i := Nat.not_lt.2 (Nat.le_of_lt hij)
  simp only [Scan.pairRaces, hij, hlt, ↓reduceIte, decide_true, hraces]
  by_cases hw : (a.kind.writes || b.kind.writes) = true
  · have hw' : (b.kind.writes || a.kind.writes) = true := by rw [Bool.or_comm]; exact hw
    simp only [hw, hw', Bool.true_and]
    exact ⟨hj.races_iff hb ha hij hw, hj.races_iff hb ha hij hw⟩
  · simp only [Bool.not_eq_true] at hw
    have hw' : (b.kind.writes || a.kind.writes) = false := by rw [Bool.or_comm]; exact hw
    simp [hw, hw', hno hw]

end Pass

/-- The race check by access and range of keys of trace `tr` of machine `S`, for every machine: one
walk of the trace that keeps each access with its position, bytes and clock (`Scan.accesses`); each
access given one entry with the range of its bytes' numbers (`Sig.key`, `keyRange`), the entries
sorted by the range's start (`keySort`), and each entry checked against the next entries that start
at most at its range's end (`rangeAny`) by `Scan.pairRaces`, against the fences of the walk of the
clocks and fences over the whole trace (`Scan.ticks`, the pass's fences by `Scan.ticks_walk`), that
walk bound once (`sc`: evaluated code would otherwise compute it again for each pair). Neither walk
checks a pair of accesses or keeps a list of them: under eager evaluation `Scan.push`'s race flag
would test each access against the earlier ones. It equals `racy` (`racyByKey_eq`). -/
def racyByKey (tr : List S.Event) : Bool :=
  let sc := Scan.ticks tr 0 ⟨[], [], [], [], [], false⟩
  rangeAny (fun e : (Nat × Nat) × (Nat × S.Access × List S.Loc × Nat) => e.1.1) (fun e => e.1.2)
    (fun e e' => sc.pairRaces e.2 e'.2)
    (keySort (fun e => e.1.1)
      ((Scan.accesses tr 0 ⟨[], [], [], [], [], false⟩).map fun x => (keyRange S x.2.2.1, x)))

/-- `racyByKey` finds a race exactly when two positions `i < j` of the trace hold accesses that
`racePair` checks, for every machine and trace. -/
theorem racyByKey_iff {tr : List S.Event} :
    racyByKey S tr = true ↔ ∃ i j, i < j ∧ j < tr.length ∧ racePair S tr i j = true := by
  have hs := scan_inv tr tr.length
  have hsc : ∀ x y, (Scan.ticks tr 0 ⟨[], [], [], [], [], false⟩).pairRaces x y =
      (scan S tr tr.length).pairRaces x y := by
    have h3 := (Scan.ticks_walk tr 0 (s := ⟨[], [], [], [], [], false⟩)
      (t := ⟨[], [], [], [], [], false⟩) rfl rfl rfl).2.2
    have hw : scan S tr tr.length = Scan.walk tr 0 ⟨[], [], [], [], [], false⟩ := by
      simp only [scan, List.take_of_length_le (Nat.le_refl _)]
    rw [hw]
    exact Scan.pairRaces_congr h3
  simp only [racyByKey, hsc]
  rw [rangeAny_iff _ _ _ (pairwise_keySort _ _)]
  generalize hE : ((Scan.accesses tr 0 ⟨[], [], [], [], [], false⟩).map
    fun x => (keyRange S x.2.2.1, x)) = E
  have hmem : ∀ {r k a L c}, (r, k, a, L, c) ∈
      keySort (fun e : (Nat × Nat) × (Nat × S.Access × List S.Loc × Nat) => e.1.1) E ↔
        r = keyRange S L ∧ tr[k]? = some (.access a) ∧ L = a.locs S ∧
          c = (scan S tr k).clock k (.access a) := by
    intro r k a L c
    rw [mem_keySort, ← hE, List.mem_map]
    constructor
    · rintro ⟨x, hx, he⟩
      simp only [Prod.mk.injEq] at he
      obtain ⟨rfl, rfl⟩ := he
      exact ⟨rfl, Scan.mem_accesses_zero.1 hx⟩
    · rintro ⟨rfl, h⟩
      exact ⟨(k, a, L, c), Scan.mem_accesses_zero.2 h, rfl⟩
  constructor
  · rintro ⟨⟨r, k, a, L, c⟩, ⟨r', k', b, L', c'⟩, he, -, ht⟩
    have h1 := hmem.1 (he.subset (by simp :
      (r, k, a, L, c) ∈ [(r, k, a, L, c), (r', k', b, L', c')]))
    have h2 := hmem.1 (he.subset (by simp :
      (r', k', b, L', c') ∈ [(r, k, a, L, c), (r', k', b, L', c')]))
    obtain ⟨-, ha, rfl, rfl⟩ := h1
    obtain ⟨-, hb, rfl, rfl⟩ := h2
    have hka := (List.getElem?_eq_some_iff.1 ha).1
    have hkb := (List.getElem?_eq_some_iff.1 hb).1
    simp only at ht
    rcases Nat.lt_trichotomy k k' with h | rfl | h
    · exact ⟨k, k', h, hkb, (hs.pairRaces_iff ha hb h (Nat.le_of_lt hkb)).1.1 ht⟩
    · simp [Scan.pairRaces] at ht
    · exact ⟨k', k, h, hka, (hs.pairRaces_iff hb ha h (Nat.le_of_lt hka)).2.1 ht⟩
  · rintro ⟨i, j, hij, hj, h⟩
    obtain ⟨a, b, ha, hb, hcf, -⟩ := (racePair_iff S).1 h
    obtain ⟨l, hla, hlb⟩ : ∃ l ∈ a.locs S, l ∈ b.locs S := by
      simp only [Access.conflict, Bool.and_eq_true, List.any_eq_true, decide_eq_true_eq] at hcf
      exact hcf.1.1
    have hp := hs.pairRaces_iff ha hb hij (Nat.le_of_lt hj)
    have hne : (keyRange S (a.locs S), i, a, a.locs S, (scan S tr i).clock i (.access a)) ≠
        (keyRange S (b.locs S), j, b, b.locs S, (scan S tr j).clock j (.access b)) := by
      intro he
      simp only [Prod.mk.injEq] at he
      omega
    have ra := keyRange_le S hla
    have rb := keyRange_le S hlb
    rcases sublist_pair hne (hmem.2 ⟨rfl, ha, rfl, rfl⟩) (hmem.2 ⟨rfl, hb, rfl, rfl⟩) with
      hs' | hs'
    · exact ⟨_, _, hs', Nat.le_trans rb.1 ra.2, hp.1.2 h⟩
    · exact ⟨_, _, hs', Nat.le_trans ra.1 rb.2, hp.2.2 h⟩

/-- **The race check by access and range of keys is the race check**, on every machine and
trace. -/
theorem racyByKey_eq (tr : List S.Event) : racyByKey S tr = racy S tr :=
  Bool.eq_iff_iff.2 ((racyByKey_iff S).trans (racy_scan tr tr.length).symm)

end MojoProof.Core
