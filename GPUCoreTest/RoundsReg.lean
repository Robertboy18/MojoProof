module

public import GPUCoreTest.RoundsBlock

/-! # A copy whose stored bytes are the bytes its loads return

GPUCoreTest/RoundsBlock.lean's `copy_all` takes the values of the copy from the candidate's
reads-from, but the stores of its fragment program store immediates: what a store writes is not
what its thread loaded. This module's fragment program loads the input into a register and stores
that register, so the byte each lane's last load returns is computed by the run from the run's own
reads-from, through a load, a register and a store.

* `dep_data`, `dep_byte` (every program, launch and run): a store that depends on a load
  (`dataDep`, the dependency of `Run.cand`) writes the bytes the load's reply carried, padded: the
  register file of the thread between the two steps holds the reply, since no load of that
  register is between them. A theorem about `Frag.sem`, for every program.
* `regP P r I`: `P` with every store sourcing the register `r` (`regI`) and the initial memory `I`.
  Its positions, labels and program order are `P`'s (`regPos`, `posLabel_reg`), so the round
  program theorems of `P` (GPUCoreTest/RoundsMulti.lean's `v_embed`, `v_bar`, `v_hsa` and
  `cands_base_irrefl`) hold of it unchanged; only its dependencies and its stored bytes differ.
* `rgL md n m I`: the copy of `n` lanes into a shared array of `m` bytes after `n` input bytes,
  `regP` of GPUCoreTest/RoundsMulti.lean's `vQ md` at the round program `rgR n` of two rounds:
  in the round `0` the lane `j` loads the input byte `j` into the register `1`; in the round `1` it
  stores the register `1` at the byte `n + j` and, after the barrier, loads the byte
  `n + (n - 1 - j)` (the mirrored lane's). `md = 1` is PTX95's form, `md = 2` the HSA model's
  fenced one.
* `rg_val` and `rg_ptx95`, `rg_sc`, `rg_hsa` (every `n`, `m`, `I`, launch at which the program is
  placed, run and Fence-SC order): at every run whose candidate PTX95 allows at an option, or that
  is SC-consistent (`md = 1`), and every run whose candidate the HSA model allows (`md = 2`), the
  candidate embeds `rgR n` with each barrier synchronizing, and `RegVal`: the last load of the lane
  `i` reads its byte from the store of the lane `n - 1 - i`, that store depends on that lane's
  input load, and the byte the run's last load returns is `I (n - 1 - i)`.
* `copy_reg` (every `n`, every `m`, every block `b` with `(b + 1) * n < 2 ^ 64`, arithmetic,
  reader whose input `0` at the block's thread index of the lane `ℓ < n` is `xs ℓ`, storage, and
  initial memory `I` that holds `xs ℓ` at each input byte `ℓ < n`): TorchLean's `runBlock` of
  `copyB UInt8 n m` is `pure` of the stores when `n ≤ m` and `undefined` when `m < n`; at `n ≤ m`,
  `RegAll`: on every such run the byte `runBlock` stores for the lane `i` is the byte the run's
  last load of the lane `i` returns; at `m < n` no candidate of `rgL md n m I` at any `md` and
  launch. `copy_reg_insts`: at `n = 2`, `m = 2`, block `0`, and `n = 4`, `m = 6`, block `3`, and
  at `n = 4`, `m = 2` the undefined case.

Not shown: that a run exists at every size (the existence of the candidates of `vQ` is
GPUCoreTest/RoundsVar.lean's `s_lin_disj`, for immediate stores); launches of more than one CTA.
-/

@[expose] public section

namespace GPUCore.Par.Rounds.FragTest

open GPUCore GPUCore.Frag GPUCore.Frag.Test GPUCore.Frag.AMDTest PTX

/-! ## The bytes a dependent store writes -/

/-- An event with a load destination is a step of one access (every program, launch and run). -/
theorem acc_of_loadDst {P : Litmus} {L : Launch} (R : Run P L) {m : R.1.E} {r : ℕ}
    (h : loadDst P (R.1.ev m) = some r) : ∃ a x y, R.1.ev m = .step a (.access [x]) y := by
  obtain ⟨a, q, y, hev, -⟩ := R.2.2.1 m
  rw [hev] at h
  cases q with
  | access as =>
    obtain ⟨x, rfl⟩ := run_access_one R hev
    exact ⟨a, x, y, hev⟩
  | _ => simp [loadDst] at h

/-- An event with a store source is a step of one access (every program, launch and run). -/
theorem acc_of_storeSrc {P : Litmus} {L : Launch} (R : Run P L) {m : R.1.E} {r : ℕ}
    (h : storeSrc P (R.1.ev m) = some r) : ∃ a x y, R.1.ev m = .step a (.access [x]) y := by
  obtain ⟨a, q, y, hev, -⟩ := R.2.2.1 m
  rw [hev] at h
  cases q with
  | access as =>
    obtain ⟨x, rfl⟩ := run_access_one R hev
    exact ⟨a, x, y, hev⟩
  | _ => simp [storeSrc] at h

/-- **A store that depends on a load writes the load's reply** (every program, launch, run, load
step `m` with the access `x` and the reply `y`, and store step `e` with the access `x'` that
depends on it, `dataDep`): `x'` writes, and its bytes are the reply's, padded to its size
(`padTo`). The registers of the thread between the two steps hold the reply in the load's
destination: each step in between is no load of it. -/
theorem dep_data {P : Litmus} {L : Launch} (R : Run P L) {m e : R.1.E} {a a' : ℕ} {x x' : Acc}
    {y y' : Option (List UInt8)} (h : dataDep P R.1.ev R.1.po m e)
    (hm : R.1.ev m = .step a (.access [x]) y) (he : R.1.ev e = .step a' (.access [x']) y') :
    x'.write = true ∧ x'.data = padTo x'.size (y.getD []) := by
  obtain ⟨hme, r, hld, hsrc, hbtw⟩ := h
  obtain ⟨t, st, rep, h0, hfr, ⟨-, ho⟩, hst, -, hpo, -⟩ := R.1.follows
  have hag : ∀ {f : R.1.E} {a₀ : ℕ} {r₀ : Request V} {y₀ : Option (List UInt8)},
      R.1.ev f = .step a₀ r₀ y₀ → (R.1.ev f).agent? = some a₀ := fun hf => by rw [hf]; rfl
  obtain ⟨b, hb1, hb2⟩ := hpo m e hme
  obtain rfl : a = b := Option.some_inj.mp ((hag hm).symm.trans hb1)
  obtain rfl : a = a' := Option.some_inj.mp (hb2.symm.trans (hag he))
  have htme : t m < t e := (ho m e a (hag hm) (hag he)).mp hme
  have hthr : ∀ n, (st a n).1 = a := by
    intro n
    induction n with
    | zero => rw [(h0 a).1]; rfl
    | succ n ih =>
      by_cases hx : ∃ f, (R.1.ev f).agent? = some a ∧ t f = n
      · obtain ⟨f, hfa, rfl⟩ := hx
        obtain ⟨a₁, r₁, y₁, hf, -⟩ := R.2.2.1 f
        obtain rfl : a = a₁ := Option.some_inj.mp (hfa.symm.trans (hag hf))
        rw [(step_ok (hst f _ _ _ hf).1).1, ih]
      · simp only [not_exists, not_and] at hx
        rw [(hfr a n hx).1, ih]
  obtain ⟨eff, heff⟩ : ∃ eff : ℕ → ℕ → List UInt8,
      ∀ n, eff n = absorb P a (st a n).2.1 (st a n).2.2 (rep a n) := ⟨_, fun _ => rfl⟩
  have hat : ∀ {f : R.1.E} {r₀ : Request V} {y₀ : Option (List UInt8)},
      R.1.ev f = .step a r₀ y₀ →
      ((∃ i, (P.instrs a)[(st a (t f)).2.1]? = some i ∧
          r₀ = request (P.instrs a) (st a (t f)).2.1 (eff (t f)) i) ∨
        ((P.instrs a)[(st a (t f)).2.1]? = none ∧ r₀ = .exit)) ∧
      eff (t f + 1) = absorb P a ((st a (t f)).2.1 + 1) (eff (t f)) y₀ := by
    intro f r₀ y₀ hf
    obtain ⟨hok, hy⟩ := hst f _ _ _ hf
    obtain ⟨-, h2, h3, h4⟩ := step_ok hok
    rw [hthr] at h3 h4
    rw [← heff] at h3 h4
    refine ⟨?_, ?_⟩
    · rcases h4 with ⟨i, hi, -, hr⟩ | ⟨hn, -, hr⟩
      · exact .inl ⟨i, hi, hr⟩
      · exact .inr ⟨hn, hr⟩
    · rw [heff (t f + 1), h2, h3, hy]
  have hinv : ∀ d, t m + 1 + d ≤ t e → eff (t m + 1 + d) r = y.getD [] := by
    intro d
    induction d with
    | zero =>
      intro _
      obtain ⟨h1, h2⟩ := hat hm
      rw [Nat.add_zero, h2]
      rcases h1 with ⟨i, hi, hr⟩ | ⟨-, hr⟩
      · rw [hm, hr, loadDst_request hi] at hld
        obtain ⟨addr, size, s, sc, hi'⟩ := hld
        simp [absorb, hi', setReg]
      · exact nomatch hr
    | succ d ih =>
      intro hd
      have ih' := ih (by omega)
      rw [← Nat.add_assoc]
      by_cases hx : ∃ f, (R.1.ev f).agent? = some a ∧ t f = t m + 1 + d
      · obtain ⟨f, hfa, hft⟩ := hx
        obtain ⟨a₁, r₁, y₁, hf, -⟩ := R.2.2.1 f
        obtain rfl : a = a₁ := Option.some_inj.mp (hfa.symm.trans (hag hf))
        have hmf : R.1.po m f := (ho m f a (hag hm) hfa).mpr (by omega)
        have hfe : R.1.po f e := (ho f e a hfa (hag he)).mpr (by omega)
        have hne := hbtw f hmf hfe
        obtain ⟨h1, h2⟩ := hat hf
        rw [← hft, h2]
        rw [← hft] at ih'
        rcases h1 with ⟨i, hi, hr⟩ | ⟨hn, -⟩
        · rw [hf, hr, ne_eq, loadDst_request hi] at hne
          cases i with
          | ld dst addr size s sc =>
            have hd' : r ≠ dst := fun h => hne ⟨addr, size, s, sc, by rw [hi, h]⟩
            simp [absorb, hi, setReg, hd', ih']
          | _ => simp [absorb, hi, ih']
        · simp [absorb, hn, ih']
      · simp only [not_exists, not_and] at hx
        rw [heff, (hfr a _ hx).1, (hfr a _ hx).2, ← heff]
        exact ih'
  have hfin : eff (t e) r = y.getD [] := by
    have := hinv (t e - (t m + 1)) (by omega)
    rwa [show t m + 1 + (t e - (t m + 1)) = t e by omega] at this
  obtain ⟨h1, -⟩ := hat he
  rcases h1 with ⟨i, hi, hr⟩ | ⟨-, hr⟩
  · rw [he, hr, storeSrc_request hi] at hsrc
    obtain ⟨addr, size, s, sc, hi'⟩ := hsrc
    rw [hi] at hi'
    obtain rfl := Option.some_inj.mp hi'
    simp only [request] at hr
    cases hr
    exact ⟨rfl, by rw [hfin]⟩
  · exact nomatch hr

/-- **A dependent store's byte is the load's reply's byte** (every program, launch, run, load `m`
and store `e` that depends on it, and `k` below the store's size): the byte the store writes at
its address plus `k` (`writeByte`) is the byte the load's reply holds at its address plus `k`
(`replyByte`), by `dep_data`. -/
theorem dep_byte {P : Litmus} {L : Launch} (R : Run P L) {m e : R.1.E}
    (h : dataDep P R.1.ev R.1.po m e) {k : ℕ} (hk : k < (evLabel P (R.1.ev e)).size) :
    writeByte R e ((evLabel P (R.1.ev e)).addr + k) =
      replyByte R m ((evLabel P (R.1.ev m)).addr + k) := by
  have ⟨_, _, hl, hs, _⟩ := h
  obtain ⟨a, x, y, hm⟩ := acc_of_loadDst R hl
  obtain ⟨a', x', y', he⟩ := acc_of_storeSrc R hs
  obtain ⟨hw, hd⟩ := dep_data R h hm he
  rw [he] at hk ⊢
  rw [hm]
  change k < x'.size at hk
  change writeByte R e (x'.addr + k) = replyByte R m (x.addr + k)
  have hw' : x'.writeAt (x'.addr + k) = some ((y.getD []).getD k 0) := by
    simp [Acc.writeAt, hw, hd, padTo, hk]
  cases y <;> simp [writeByte, replyByte, he, hm, hw']

/-- A step of one access whose label reads `ℓ` reads `ℓ` (every program, thread, access, reply
and byte). -/
theorem reads_acc (P : Litmus) {a : ℕ} {x : Acc} {y : Option (List UInt8)} {ℓ : ℕ}
    (h1 : (evLabel P (.step a (.access [x]) y)).IsRead)
    (h2 : (evLabel P (.step a (.access [x]) y)).Byte ℓ) :
    (Event.step a (.access [x]) y : Event V).Reads ℓ := by
  rw [reads_one]
  obtain ⟨-, h3, h4⟩ := h2
  show x.write = false ∧ x.addr ≤ ℓ ∧ ℓ < x.addr + x.size
  refine ⟨?_, h3, h4⟩
  cases hw : x.write
  · rfl
  · simp [evLabel, hw, PTX.Label.IsRead] at h1

/-- The label of a position at the instruction `i` (every program and position). -/
theorem posLabel_at {P : Litmus} {p : InstrPos P} {i : Instr}
    (h : (P.instrs p.1.1)[p.1.2]? = some i) :
    posLabel P p =
      evLabel P (.step p.1.1 (request (P.instrs p.1.1) p.1.2 (fun _ => []) i) none) := by
  simp only [posLabel, h]

/-! ## Stores from a register -/

/-- The instruction `i` with a store's source the register `r`. -/
def regI (r : ℕ) : Instr → Instr
  | .ld dst addr size s sc => .ld dst addr size s sc
  | .st addr size _ s sc => .st addr size (.reg r) s sc
  | .arrive id => .arrive id
  | .wait id => .wait id
  | .fence s sc => .fence s sc

/-- The program `P` with every store's source the register `r` (`regI`) and the initial
memory `I`. -/
def regP (P : Litmus) (r : ℕ) (I : ℕ → UInt8) : Litmus :=
  { P with threads := P.threads.map (List.map (regI r)), init := I }

/-- The instructions of `regP P r I` are `P`'s through `regI r`. -/
theorem instrs_reg (P : Litmus) (r : ℕ) (I : ℕ → UInt8) (a : ℕ) :
    (regP P r I).instrs a = (P.instrs a).map (regI r) := by
  simp only [Litmus.instrs, regP, List.getD_eq_getElem?_getD, List.getElem?_map]
  cases P.threads[a]? <;> rfl

/-- The positions of `regP P r I` are `P`'s. -/
def regPos (P : Litmus) (r : ℕ) (I : ℕ → UInt8) : InstrPos (regP P r I) ≃ InstrPos P where
  toFun p := ⟨p.1, by
    have h := p.2
    rw [instrs_reg, List.length_map] at h
    exact ⟨by simpa [regP] using h.1, h.2⟩⟩
  invFun p := ⟨p.1, by
    rw [instrs_reg, List.length_map]
    exact ⟨by simpa [regP] using p.2.1, p.2.2⟩⟩
  left_inv _ := rfl
  right_inv _ := rfl

/-- `regI` keeps the barrier phases. -/
theorem arrivePhase_reg (is : List Instr) (r id pc : ℕ) :
    arrivePhase (is.map (regI r)) id pc = arrivePhase is id pc := by
  unfold arrivePhase
  rw [← List.map_take, List.filter_map, List.length_map]
  congr 1
  exact List.filter_congr fun i _ => by cases i <;> simp [regI]

/-- `regI` keeps the waited phases. -/
theorem waitedPhase_reg (is : List Instr) (r id pc : ℕ) :
    waitedPhase (is.map (regI r)) id pc = waitedPhase is id pc := by
  unfold waitedPhase
  rw [arrivePhase_reg]

/-- `regI` keeps the label of a step (a label holds no stored bytes). -/
theorem label_reg (P : Litmus) (r : ℕ) (I : ℕ → UInt8) (a pc : ℕ) (regs : ℕ → List UInt8)
    (i : Instr) (y : Option (List UInt8)) :
    evLabel (regP P r I) (.step a (request ((P.instrs a).map (regI r)) pc regs (regI r i)) y) =
      evLabel P (.step a (request (P.instrs a) pc regs i) y) := by
  cases i with
  | arrive id => simp only [regI, request, arrivePhase_reg]; rfl
  | wait id => simp only [regI, request, waitedPhase_reg]; rfl
  | _ => rfl

/-- **The labels of `regP P r I` are `P`'s** at the same positions (every `P`, `r`, `I` and
position). -/
theorem posLabel_reg (P : Litmus) (r : ℕ) (I : ℕ → UInt8) (p : InstrPos (regP P r I)) :
    posLabel (regP P r I) p = posLabel P (regPos P r I p) := by
  obtain ⟨⟨a, j⟩, hp⟩ := p
  show (match ((regP P r I).instrs a)[j]? with
      | some i =>
        evLabel (regP P r I) (.step a (request ((regP P r I).instrs a) j (fun _ => []) i) none)
      | none => evLabel (regP P r I) (.step a .exit none)) =
    (match (P.instrs a)[j]? with
      | some i => evLabel P (.step a (request (P.instrs a) j (fun _ => []) i) none)
      | none => evLabel P (.step a .exit none))
  rw [instrs_reg, List.getElem?_map]
  cases (P.instrs a)[j]? with
  | none => rfl
  | some i => exact label_reg P r I a j _ i none

/-- **A candidate of `regP P r I` at `P`'s positions** (every program `P`, register `r`, initial
memory `I`, candidate `X` and numbering `pos` of its events by the positions of `regP P r I` at
which `X` has their labels and program order): `X` has the labels of `P` at `regPos`
(`posLabel_reg`) and that program order, finitely many events (`pos_finite`), and labels of one
view and generic (`cands_view`). -/
theorem reg_frame {P : Litmus} {r : ℕ} {I : ℕ → UInt8} {X : PTX.Cand}
    (pos : X.E ≃ InstrPos (regP P r I)) (hlab : ∀ e, X.lab e = posLabel _ (pos e))
    (hpo : ∀ e e', X.po e e' ↔ (pos e).1.1 = (pos e').1.1 ∧ (pos e).1.2 < (pos e').1.2) :
    (∀ e, X.lab e = posLabel P ((pos.trans (regPos P r I)) e)) ∧
      (∀ e e', X.po e e' ↔ ((pos.trans (regPos P r I)) e).1.1 =
        ((pos.trans (regPos P r I)) e').1.1 ∧
        ((pos.trans (regPos P r I)) e).1.2 < ((pos.trans (regPos P r I)) e').1.2) ∧
      Finite X.E ∧ (∀ a b, (X.lab a).view = (X.lab b).view) ∧ ∀ a, (X.lab a).Generic := by
  have := pos_finite P
  have hlab' : ∀ e, X.lab e = posLabel P ((pos.trans (regPos P r I)) e) :=
    fun e => (hlab e).trans (posLabel_reg P r I (pos e))
  exact ⟨hlab', hpo, Finite.of_equiv _ (pos.trans (regPos P r I)).symm, cands_view _ hlab'⟩

/-- **Base causality order of a candidate of a program of rounds is irreflexive** (every `md`, `z`,
`n`, `k`, `p`, `q`, `wa`, `ra` and `B`, candidate with the labels and program order of
`vQ md z n k p q wa ra B` at `pos`, fence proxy and event): `cands_base_irrefl` at `v_prog`. -/
theorem v_irrefl {md : ℕ} {z : ℕ → ℕ → ℕ} {n k : ℕ} {p q : ℕ → ℕ → ℕ} {wa ra : ℕ → ℕ → ℕ → ℕ}
    {B : ℕ} {X : PTX.Cand} (pos : X.E ≃ InstrPos (vQ md z n k p q wa ra B))
    (hlab : ∀ e, X.lab e = posLabel _ (pos e))
    (hpo : ∀ e e', X.po e e' ↔ (pos e).1.1 = (pos e').1.1 ∧ (pos e).1.2 < (pos e').1.2)
    (fp : FenceProxy) (a : X.E) : ¬ X.Base fp a a :=
  let ⟨hP, hW, hF, hS⟩ := v_prog md z n k p q wa ra B
  cands_base_irrefl hP hW hF hS pos hlab hpo fp a

/-! ## The copy through a register -/

/-- One byte per access. -/
abbrev rgZ : ℕ → ℕ → ℕ := fun _ _ => 1
/-- No store in the round `0`, one in the round `1`. -/
abbrev rgP : ℕ → ℕ → ℕ := fun r _ => r
/-- One load in each round. -/
abbrev rgQ : ℕ → ℕ → ℕ := fun _ _ => 1
/-- The lane `i` stores at the byte `n + i`. -/
abbrev rgWa (n : ℕ) : ℕ → ℕ → ℕ → ℕ := fun _ i _ => n + i
/-- The lane `i` loads the input byte `i` in the round `0` and the byte `n + (n - 1 - i)` in the
round `1`. -/
abbrev rgRa (n : ℕ) : ℕ → ℕ → ℕ → ℕ := fun r i _ => if r = 0 then i else n + (n - 1 - i)

/-- The round program of the copy of `n` lanes. -/
abbrev rgR (n : ℕ) : Rounds ℕ := vR rgZ n 2 rgP rgQ (rgWa n) (rgRa n)

/-- The copy's fragment program with immediate stores, `n` input bytes and `m` shared bytes. -/
abbrev rgV (md n m : ℕ) : Litmus := vQ md rgZ n 2 rgP rgQ (rgWa n) (rgRa n) (n + m)

/-- **The copy's fragment program**: `rgV md n m` with each store storing the register `1`, into
which the lane's round-`0` load loads its input byte, and the initial memory `I`. -/
abbrev rgL (md n m : ℕ) (I : ℕ → UInt8) : Litmus := regP (rgV md n m) 1 I

/-- The last load of the lane `i`. -/
abbrev rgRd (n : ℕ) (i : Fin n) : (rgR n).Ev := vrdE 1 i 0 (by simp)

/-- The store of the lane `n - 1 - i`. -/
abbrev rgWr (n : ℕ) (i : Fin n) : (rgR n).Ev :=
  vwrE 1 ⟨n - 1 - i, by have := i.2; omega⟩ 0 (by simp)

/-- The input load of the lane `n - 1 - i`. -/
abbrev rgLd (n : ℕ) (i : Fin n) : (rgR n).Ev :=
  vrdE 0 ⟨n - 1 - i, by have := i.2; omega⟩ 0 (by simp)

/-- The map of `rgR n`'s events to a candidate's at the positions `pos`. -/
abbrev rgF {md n m : ℕ} {I : ℕ → UInt8} {E : Type} (pos : E ≃ InstrPos (rgL md n m I))
    (x : (rgR n).Ev) : E :=
  (pos.trans (regPos _ 1 I)).symm (vp md rgZ n 2 rgP rgQ (rgWa n) (rgRa n) (n + m) x)

/-- The stores of `rgR n` are disjoint. -/
theorem rgD (n : ℕ) : (rgR n).DisjointWrites :=
  v_disj fun r hr i _ i' _ j hj j' hj' hne => by
    change j < r at hj
    change j' < r at hj'
    simp only [ne_eq, Prod.mk.injEq] at hne
    show n + i + 1 ≤ n + i' ∨ n + i' + 1 ≤ n + i
    omega

/-- The start of the round `0` of a lane. -/
theorem rg_vst0 (md n a : ℕ) : vst md rgZ rgP rgQ (rgWa n) (rgRa n) a 0 = 0 := by
  simp [vst]

/-- The start of the round `1` of a lane. -/
theorem rg_vst1 (md n a : ℕ) :
    vst md rgZ rgP rgQ (rgWa n) (rgRa n) a 1 = 1 + 2 * (wsync md).length := by
  simp [vst, vb_len]

/-- The instructions of `rgL md n m I` in the round `r` of the lane `a`. -/
theorem rg_get {md n m a r o : ℕ} {I : ℕ → UInt8} (ha : a < n) (hr : r < 2)
    (ho : o < r + 1 + 2 * (wsync md).length) :
    ((rgL md n m I).instrs a)[vst md rgZ rgP rgQ (rgWa n) (rgRa n) a r + o]? =
      ((mblk md 1 r 1 (rgWa n r a) (rgRa n r a))[o]?).map (regI 1) := by
  rw [instrs_reg, List.getElem?_map, vget ha hr ho]

/-- The position of the input load of the lane `n - 1 - i`. -/
theorem rg_pLd (md n m : ℕ) (i : Fin n) :
    (vp md rgZ n 2 rgP rgQ (rgWa n) (rgRa n) (n + m) (rgLd n i)).1 =
      (n - 1 - i, (wsync md).length) := by
  simp [vp, vpos, rgLd, vrdE, voff, rgP, rgZ, rg_vst0]

/-- The position of the store of the lane `n - 1 - i`. -/
theorem rg_pWr (md n m : ℕ) (i : Fin n) :
    (vp md rgZ n 2 rgP rgQ (rgWa n) (rgRa n) (n + m) (rgWr n i)).1 =
      (n - 1 - i, 1 + 2 * (wsync md).length) := by
  simp [vp, vpos, rgWr, vwrE, voff, rgZ, rg_vst1]

/-- **What the copy's run does, at the round program's map** (`RegVal`; `n`, `m`, `I`, run `R`
of `rgL md n m I` at `L` and map `f` of `rgR n`'s events): for each lane `i`, its last load reads
the byte `n + (n - 1 - i)` from the store of the lane `n - 1 - i`, that store depends on that
lane's input load (`dataDep`), and the run's last load of the lane `i` returns
`I (n - 1 - i)`. -/
def RegVal {md n m : ℕ} {I : ℕ → UInt8} {L : Launch} (R : Run (rgL md n m I) L)
    (f : (rgR n).Ev → R.1.E) : Prop :=
  ∀ i : Fin n, R.1.rf (f (rgWr n i)) (f (rgRd n i)) (n + (n - 1 - i)) ∧
    dataDep (rgL md n m I) R.1.ev R.1.po (f (rgLd n i)) (f (rgWr n i)) ∧
    replyByte R (f (rgRd n i)) (n + (n - 1 - i)) = I (n - 1 - i)

/-- **The copy's run from the round value** (every `md`, `n`, `m`, `I`, launch, run `R` of
`rgL md n m I`, Fence-SC order `sc`, positions `pos` with `Frag.Cands`' program order,
dependencies and labels, one source per byte, and synchronization `s` at which `XValue` holds at
`rgF pos`): `RegVal` at `rgF pos`. The last load of each lane reads from the mirrored lane's store
(`xv_rf`), which writes the byte its input load returned (`dep_byte`), which reads from no store
(`xv_rf`: no store of `rgR n` is at an input byte), so it is the initial byte (`reply_init`). -/
theorem rg_val {md n m : ℕ} {I : ℕ → UInt8} {L : Launch} (R : Run (rgL md n m I) L)
    (sc : R.1.E → R.1.E → Prop) (pos : R.1.E ≃ InstrPos (rgL md n m I))
    (hpo : ∀ e e', R.1.po e e' ↔ (pos e).1.1 = (pos e').1.1 ∧ (pos e).1.2 < (pos e').1.2)
    (hdep : ∀ w e, dataDep (rgL md n m I) R.1.ev R.1.po w e ↔ R.1.po w e ∧ ∃ r,
      (∃ addr size s sc,
        ((rgL md n m I).instrs (pos w).1.1)[(pos w).1.2]? = some (.ld r addr size s sc)) ∧
      (∃ addr size s sc,
        ((rgL md n m I).instrs (pos e).1.1)[(pos e).1.2]? = some (.st addr size (.reg r) s sc)) ∧
      ∀ m', R.1.po w m' → R.1.po m' e → ¬ ∃ addr size s sc,
        ((rgL md n m I).instrs (pos m').1.1)[(pos m').1.2]? = some (.ld r addr size s sc))
    (hlab : ∀ e, evLabel (rgL md n m I) (R.1.ev e) = posLabel (rgL md n m I) (pos e))
    (hu : ∀ w w' e ℓ, R.1.rf w e ℓ → R.1.rf w' e ℓ → w = w') {s : R.1.E → R.1.E → Prop}
    (hv : XValue (R.cand sc) (rgF pos) s) : RegVal R (rgF pos) := by
  intro i
  have hi : (i : ℕ) < n := i.2
  have hj : n - 1 - (i : ℕ) < n := by omega
  have hpos : ∀ x, (pos (rgF pos x)).1 = (vp md rgZ n 2 rgP rgQ (rgWa n) (rgRa n) (n + m) x).1 :=
    fun x => by simp only [rgF, Equiv.symm_trans_apply, Equiv.apply_symm_apply]; rfl
  have hLd := (hpos (rgLd n i)).trans (rg_pLd md n m i)
  have hWr := (hpos (rgWr n i)).trans (rg_pWr md n m i)
  -- the input load, the store and the instructions between them
  have hldI : ((rgL md n m I).instrs (pos (rgF pos (rgLd n i))).1.1)[(pos (rgF pos
      (rgLd n i))).1.2]? = some (.ld 1 (n - 1 - i) 1 .weak .cta) := by
    rw [hLd]
    show ((rgL md n m I).instrs (n - 1 - i))[(wsync md).length]? = _
    rw [show (wsync md).length = vst md rgZ rgP rgQ (rgWa n) (rgRa n) (n - 1 - i) 0 +
      (0 + (wsync md).length + 0) by rw [rg_vst0]; omega,
      rg_get hj (by norm_num) (by omega), mblk_ld_at (by norm_num)]
    simp [mld, regI]
  have hstI : ((rgL md n m I).instrs (pos (rgF pos (rgWr n i))).1.1)[(pos (rgF pos
      (rgWr n i))).1.2]? = some (.st (n + (n - 1 - i)) 1 (.reg 1) .weak .cta) := by
    rw [hWr]
    show ((rgL md n m I).instrs (n - 1 - i))[1 + 2 * (wsync md).length]? = _
    rw [show 1 + 2 * (wsync md).length = vst md rgZ rgP rgQ (rgWa n) (rgRa n) (n - 1 - i) 1 + 0 by
      rw [rg_vst1]; omega, rg_get hj (by norm_num) (by omega), mblk_st_at (by norm_num)]
    simp [mst, regI]
  have hdd : dataDep (rgL md n m I) R.1.ev R.1.po (rgF pos (rgLd n i)) (rgF pos (rgWr n i)) := by
    refine (hdep _ _).2 ⟨(hpo _ _).2 ⟨by rw [hpos, hpos]; rfl, ?_⟩, 1, ⟨_, _, _, _, hldI⟩,
      ⟨_, _, _, _, hstI⟩, ?_⟩
    · rw [hLd, hWr]
      show (wsync md).length < 1 + 2 * (wsync md).length
      omega
    · intro m' h1 h2 ⟨addr, size, s', sc', hl⟩
      obtain ⟨ht1, hp1⟩ := (hpo _ _).1 h1
      obtain ⟨ht2, hp2⟩ := (hpo _ _).1 h2
      rw [hLd] at ht1 hp1
      rw [hWr] at ht2 hp2
      rcases hq : pos m' with ⟨⟨a', pc'⟩, hq'⟩
      rw [hq] at ht1 hp1 ht2 hp2 hl
      change n - 1 - (i : ℕ) = a' at ht1
      change (wsync md).length < pc' at hp1
      change pc' < 1 + 2 * (wsync md).length at hp2
      subst ht1
      change ((rgL md n m I).instrs (n - 1 - i))[pc']? = _ at hl
      rw [show pc' = vst md rgZ rgP rgQ (rgWa n) (rgRa n) (n - 1 - i) 0 +
        (0 + (wsync md).length + 1 + (pc' - (wsync md).length - 1)) by rw [rg_vst0]; omega,
        rg_get hj (by norm_num) (by omega), mblk_bar2 (by omega)] at hl
      cases hw : (wsync md)[pc' - (wsync md).length - 1]? with
      | none => rw [hw] at hl; exact nomatch hl
      | some w =>
        rw [hw] at hl
        cases w with
        | ld dst a b c d => exact wsync_ld hw
        | _ => simp [regI] at hl
  -- the last load reads from the mirrored lane's store
  have hrf : R.1.rf (rgF pos (rgWr n i)) (rgF pos (rgRd n i)) (n + (n - 1 - i)) :=
    (xv_rf hv hu (y := rgRd n i) (ℓ := n + (n - 1 - i)) (by rw [rloc_vrdE]; simp)).1
      (rgWr n i) (by rw [wloc_vwrE]; simp) le_rfl fun _ _ h => h
  -- the input load reads from no store
  have hrl : (rgR n).rloc (rgLd n i) = some (n - 1 - i) := by rw [rloc_vrdE]; simp
  have hno : ∀ w, ¬ R.1.rf w (rgF pos (rgLd n i)) (n - 1 - i) :=
    (xv_rf hv hu (y := rgLd n i) (ℓ := n - 1 - i) hrl).2 fun x hx => by
      exfalso
      rcases x with ⟨r', i', t | _ | _ | _ | _ | _⟩ <;> simp [Rounds.wloc] at hx
      simp [vR, rgWa, rgZ] at hx
      omega
  have hlw := (hlab _).trans (posLabel_at hstI)
  have hll := (hlab _).trans (posLabel_at hldI)
  have hb := dep_byte R hdd (k := 0) (by rw [hlw]; exact Nat.one_pos)
  rw [hlw, hll] at hb
  change writeByte R _ (n + (n - 1 - i) + 0) = replyByte R _ (n - 1 - i + 0) at hb
  obtain ⟨a, x, y, hev⟩ := acc_of_loadDst R hdd.2.choose_spec.1
  have hrd : (R.1.ev (rgF pos (rgLd n i))).Reads (n - 1 - i) := by
    have h1 : (evLabel (rgL md n m I) (R.1.ev (rgF pos (rgLd n i)))).IsRead := by
      rw [hll]; exact .inl rfl
    have h2 : (evLabel (rgL md n m I) (R.1.ev (rgF pos (rgLd n i)))).Byte (n - 1 - i) := by
      rw [hll]; exact ⟨.inl (.inl rfl), le_rfl, Nat.lt_succ_self _⟩
    rw [hev] at h1 h2 ⊢
    exact reads_acc _ h1 h2
  refine ⟨hrf, hdd, ?_⟩
  rw [reply_rf R hrf, ← Nat.add_zero (n + (n - 1 - i)), hb, Nat.add_zero]
  exact reply_init R hrd hno

/-- **The copy's runs PTX95 allows** (every `n`, `m`, `I`, launch `L` at which `rgL 1 n m I` is
placed, run `R`, Fence-SC order `sc` and option `o` at which PTX95 allows `R.cand sc`): the
candidate embeds `rgR n` at `rgF` (`v_embed` through `regPos`), each barrier is a `Cand.BarSW`
edge (`v_bar`), and `RegVal` (`rg_val` at `ptx95_round_value`). -/
theorem rg_ptx95 {n m : ℕ} {I : ℕ → UInt8} {L : Launch} (hL : (rgL 1 n m I).Placed L)
    (R : Run (rgL 1 n m I) L) (sc : R.1.E → R.1.E → Prop) {o : PTXOptions}
    (hA : (R.cand sc).Allowed o) :
    ∃ f, CandEmbeds (rgR n) (R.cand sc) f ∧
      (∀ x y, (rgR n).Bar x y → (R.cand sc).BarSW (f x) (f y)) ∧ RegVal R f := by
  obtain ⟨-, -, pos, hlab, hpo, hrf, hu, -, -, hdep⟩ := cands_of_run hL R sc
  obtain ⟨hlab', hpo', _, hvw, hg⟩ := reg_frame pos hlab hpo
  have hE := v_embed (.inl rfl) _ hlab' hpo'
  have hbar := v_bar _ hlab'
  exact ⟨_, hE, hbar, rg_val R sc pos hpo hdep hlab hu fun V rv wv init hrv hi y ℓ hy =>
    ptx95_round_value (rgD n) hA hvw hg (fun w r ℓ h => (hrf w r ℓ h).2.2.2.2.1)
      (v_irrefl _ hlab' hpo' _) hE hbar rv wv init hrv hi hy⟩

/-- **The copy's SC-consistent runs** (every `n`, `m`, `I`, launch `L` at which `rgL 1 n m I` is
placed, run `R` and Fence-SC order `sc` at which `R.cand sc` is SC-consistent): as `rg_ptx95`, at
`sc_round_value`. -/
theorem rg_sc {n m : ℕ} {I : ℕ → UInt8} {L : Launch} (hL : (rgL 1 n m I).Placed L)
    (R : Run (rgL 1 n m I) L) (sc : R.1.E → R.1.E → Prop) (hX : (R.cand sc).SCConsistent) :
    ∃ f, CandEmbeds (rgR n) (R.cand sc) f ∧
      (∀ x y, (rgR n).Bar x y → (R.cand sc).BarSW (f x) (f y)) ∧ RegVal R f := by
  obtain ⟨-, -, pos, hlab, hpo, -, hu, -, -, hdep⟩ := cands_of_run hL R sc
  obtain ⟨hlab', hpo', _, -⟩ := reg_frame pos hlab hpo
  have hE := v_embed (.inl rfl) _ hlab' hpo'
  have hbar := v_bar _ hlab'
  exact ⟨_, hE, hbar, rg_val R sc pos hpo hdep hlab hu fun V rv wv init hrv hi y ℓ hy =>
    sc_round_value (rgD n) hX hE hbar rv wv init hrv hi hy⟩

/-- **The copy's runs the HSA model allows** (every `n`, `m`, `I`, launch `L` at which
`rgL 2 n m I` is placed, run `R` and Fence-SC order `sc` at which `R.cand sc` is HSA-consistent):
the candidate embeds `rgR n` at `rgF`, each barrier is a `Cand.HsaBarSync` edge (`v_hsa`), and
`RegVal` (`rg_val` at `amd_round_value`). -/
theorem rg_hsa {n m : ℕ} {I : ℕ → UInt8} {L : Launch} (hL : (rgL 2 n m I).Placed L)
    (R : Run (rgL 2 n m I) L) (sc : R.1.E → R.1.E → Prop) (hX : (R.cand sc).AMDConsistent) :
    ∃ f, CandEmbeds (rgR n) (R.cand sc) f ∧
      (∀ x y, (rgR n).Bar x y → (R.cand sc).HsaBarSync (f x) (f y)) ∧ RegVal R f := by
  obtain ⟨-, -, pos, hlab, hpo, hrf, hu, -, -, hdep⟩ := cands_of_run hL R sc
  obtain ⟨hlab', hpo', _, -⟩ := reg_frame pos hlab hpo
  have hE := v_embed (.inr rfl) _ hlab' hpo'
  have hbar := v_hsa _ hlab' hpo'
  exact ⟨_, hE, hbar, rg_val R sc pos hpo hdep hlab hu fun V rv wv init hrv hi y ℓ hy =>
    amd_round_value (rgD n) hX (fun w r ℓ h => (hrf w r ℓ h).2.2.2.2.1) hE hbar rv wv init hrv
      hi hy⟩

/-- **The copy into fewer bytes than lanes is not in bounds** (every `md`, `n`, `m < n` and
`I`): the lane `n - 1` stores one byte at the byte `n + (n - 1)`, past the `n + m` bytes. -/
theorem rg_not_inb {md n m : ℕ} {I : ℕ → UInt8} (hm : m < n) : ¬ (rgL md n m I).InBounds := by
  intro h
  have ht : ((List.range 2).flatMap (vb md rgZ rgP rgQ (rgWa n) (rgRa n) (n - 1))).map (regI 1) ∈
      (rgL md n m I).threads :=
    List.mem_map.2 ⟨_, List.mem_map.2 ⟨n - 1, List.mem_range.2 (by omega), rfl⟩, rfl⟩
  have h0 := h _ ht _ (List.mem_map.2 ⟨_, List.mem_flatMap.2 ⟨1, List.mem_range.2 (by norm_num),
    List.mem_of_getElem? (mblk_st_at (md := md) (z := 1) (p := 1) (q := 1) (d := 0)
      (a := rgWa n 1 (n - 1)) (b := rgRa n 1 (n - 1)) Nat.one_pos)⟩, rfl⟩)
  obtain ⟨-, h1, -⟩ := h0
  change n + (n - 1) + 1 ≤ n + m at h1
  omega

/-! ## TorchLean's copy at the run's bytes -/

/-- **The copy stores the bytes its runs load** (`n` lanes, `m` slots, block `b`, arithmetic `A`
and reader `read` over bytes, storage `junk`, initial memory `I`): whenever `runBlock` of
`copyB UInt8 n m` stores `out`, at every launch `L`, on every run `R` of `rgL 1 n m I` at `L`,
where it is placed, whose candidate PTX95 allows at an option or is SC-consistent, and on every
run of `rgL 2 n m I` at `L`, where it is placed, whose candidate the HSA model allows, there is an
embedding `f` of `rgR n` with each barrier synchronizing (`Cand.BarSW`; `Cand.HsaBarSync`) at
which `RegVal R f` holds and the entry `i` of `out` is the thread index of the lane `i` with the
byte the run's last load of the lane `i` returns (`replyByte`). -/
def RegAll (n m b : ℕ) (A : TorchLean.Kernel.Arithmetic UInt8)
    (read : TorchLean.Kernel.Reader UInt8) (junk : TorchLean.Kernel.Block.Shared UInt8)
    (I : ℕ → UInt8) : Prop :=
  ∀ out, (copyB UInt8 n m).runBlock A read b junk = pure out → ∀ L,
    ((rgL 1 n m I).Placed L → ∀ (R : Run (rgL 1 n m I) L) sc,
      ((∃ o, (R.cand sc).Allowed o) ∨ (R.cand sc).SCConsistent) →
      ∃ f, CandEmbeds (rgR n) (R.cand sc) f ∧
        (∀ x y, (rgR n).Bar x y → (R.cand sc).BarSW (f x) (f y)) ∧ RegVal R f ∧
        ∀ i : Fin n, out[(i : ℕ)]? = some (TorchLean.Kernel.Block.thread n b i,
          replyByte R (f (rgRd n i)) (n + (n - 1 - i)))) ∧
    ((rgL 2 n m I).Placed L → ∀ (R : Run (rgL 2 n m I) L) sc, (R.cand sc).AMDConsistent →
      ∃ f, CandEmbeds (rgR n) (R.cand sc) f ∧
        (∀ x y, (rgR n).Bar x y → (R.cand sc).HsaBarSync (f x) (f y)) ∧ RegVal R f ∧
        ∀ i : Fin n, out[(i : ℕ)]? = some (TorchLean.Kernel.Block.thread n b i,
          replyByte R (f (rgRd n i)) (n + (n - 1 - i))))

/-- **TorchLean's copy against the copy's runs** (every `n`, every `m`, block `b`
with `(b + 1) * n < 2 ^ 64`, arithmetic `A` and reader `read` over bytes whose input `0` at the
block's thread index of the lane `ℓ < n` is `xs ℓ`, storage `junk`, and initial memory `I` holding
`xs ℓ` at each input byte `ℓ < n`): `runBlock` of `copyB UInt8 n m` stores `xs (n - 1 - ℓ)` for
the lane `ℓ` when `n ≤ m` and is `undefined` when `m < n` (`copy_all`); at `n ≤ m`, `RegAll`
(`rg_ptx95`, `rg_sc`, `rg_hsa`: the byte the run's last load returns is `I (n - 1 - i)`, carried
by the run from the input load through the register and the mirrored lane's store); at `m < n`,
no candidate of `rgL md n m I` is in `Frag.Cands` at any `md` and launch (`rg_not_inb`), so it has
no run (`cands_of_run`). -/
theorem copy_reg (A : TorchLean.Kernel.Arithmetic UInt8) (read : TorchLean.Kernel.Reader UInt8)
    {n m b : ℕ} (h64 : (b + 1) * n < 2 ^ 64) (xs : ℕ → UInt8)
    (hx : ∀ ℓ < n, read 0 (TorchLean.Kernel.Block.thread n b ℓ) = .ok (xs ℓ))
    (junk : TorchLean.Kernel.Block.Shared UInt8) {I : ℕ → UInt8} (hI : ∀ ℓ < n, I ℓ = xs ℓ) :
    (copyB UInt8 n m).runBlock A read b junk =
      (if n ≤ m then pure (((List.range n).map fun ℓ =>
        [(TorchLean.Kernel.Block.thread n b ℓ, xs (n - 1 - ℓ))]).flatten)
      else TorchLean.Kernel.Block.undefined) ∧
    (n ≤ m → RegAll n m b A read junk I) ∧
    (m < n → ∀ md L X, ¬ Cands (rgL md n m I) L X) := by
  have hrb := (copy_all A read (m := m) h64 xs hx junk).1
  refine ⟨hrb, fun hm => ?_, fun hm _ _ _ hC => rg_not_inb hm hC.2.1⟩
  rw [ite_eq_left hm] at hrb
  have hout : ∀ out, (copyB UInt8 n m).runBlock A read b junk = pure out → ∀ i : Fin n,
      out[(i : ℕ)]? = some (TorchLean.Kernel.Block.thread n b i, xs (n - 1 - i)) :=
    fun out ho i => by
      rw [← copy_pure_inj (hrb.symm.trans ho),
        copy_flatten (fun ℓ => (TorchLean.Kernel.Block.thread n b ℓ, xs (n - 1 - ℓ))),
        List.getElem?_map, List.getElem?_range i.2]
      rfl
  have key : ∀ {md : ℕ} {L : Launch} (R : Run (rgL md n m I) L) (f : (rgR n).Ev → R.1.E) out,
      RegVal R f → (copyB UInt8 n m).runBlock A read b junk = pure out → ∀ i : Fin n,
        out[(i : ℕ)]? = some (TorchLean.Kernel.Block.thread n b i,
          replyByte R (f (rgRd n i)) (n + (n - 1 - i))) := fun R f out hv ho i => by
    rw [hout out ho i, (hv i).2.2, hI _ (by have := i.2; omega)]
  intro out ho L
  refine ⟨fun hL R sc hA => ?_, fun hL R sc hX => ?_⟩
  · rcases hA with ⟨o, hA⟩ | hA
    · obtain ⟨f, hE, hb, hv⟩ := rg_ptx95 hL R sc hA
      exact ⟨f, hE, hb, hv, key R f out hv ho⟩
    · obtain ⟨f, hE, hb, hv⟩ := rg_sc hL R sc hA
      exact ⟨f, hE, hb, hv, key R f out hv ho⟩
  · obtain ⟨f, hE, hb, hv⟩ := rg_hsa hL R sc hX
    exact ⟨f, hE, hb, hv, key R f out hv ho⟩

/-- The reader of the instances over bytes: the input at an index is its low byte. -/
def regRead : TorchLean.Kernel.Reader UInt8 := fun _ i => .ok i.toUInt8

/-- **Three instances of `copy_reg`** (every arithmetic over bytes and storage; the reader
`regRead`, the initial memory the inputs): `RegAll` at `n = 2`, `m = 2`, block `0` and at `n = 4`,
`m = 6`, block `3`; at `n = 4`, `m = 2`, block `1`, `runBlock` is `undefined` and `rgL md 4 2 I`
has no candidate at any `md`, launch and initial memory. -/
theorem copy_reg_insts (A : TorchLean.Kernel.Arithmetic UInt8)
    (junk : TorchLean.Kernel.Block.Shared UInt8) :
    RegAll 2 2 0 A regRead junk (fun ℓ => (TorchLean.Kernel.Block.thread 2 0 ℓ).toUInt8) ∧
    RegAll 4 6 3 A regRead junk (fun ℓ => (TorchLean.Kernel.Block.thread 4 3 ℓ).toUInt8) ∧
    (copyB UInt8 4 2).runBlock A regRead 1 junk = TorchLean.Kernel.Block.undefined ∧
    ∀ md L I X, ¬ Cands (rgL md 4 2 I) L X := by
  have h2 := copy_reg A regRead (n := 2) (m := 2) (b := 0) (by norm_num)
    (fun ℓ => (TorchLean.Kernel.Block.thread 2 0 ℓ).toUInt8) (fun _ _ => rfl) junk
    (fun _ _ => rfl)
  have h4 := copy_reg A regRead (n := 4) (m := 6) (b := 3) (by norm_num)
    (fun ℓ => (TorchLean.Kernel.Block.thread 4 3 ℓ).toUInt8) (fun _ _ => rfl) junk
    (fun _ _ => rfl)
  have h1 := copy_reg A regRead (n := 4) (m := 2) (b := 1) (by norm_num)
    (fun ℓ => (TorchLean.Kernel.Block.thread 4 1 ℓ).toUInt8) (fun _ _ => rfl) junk
    (I := fun ℓ => (TorchLean.Kernel.Block.thread 4 1 ℓ).toUInt8) (fun _ _ => rfl)
  rw [ite_eq_right (show ¬ (4 : ℕ) ≤ 2 by norm_num)] at h1
  exact ⟨h2.2.1 (by norm_num), h4.2.1 (by norm_num), h1.1,
    fun _ _ _ _ hC => rg_not_inb (by norm_num) hC.2.1⟩

end GPUCore.Par.Rounds.FragTest
