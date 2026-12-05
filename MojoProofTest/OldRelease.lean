import MojoProof.Sym.SchedWait
import MojoProofTest.TensorCoreGrid

/-! The statements of `Grid.fire_barrier` and `Grid.fire_mma` without their premise
`irreducibleAt = none` are false at every context (`old_false`, `old_mma_false`). The barrier's: a
block of one thread waiting at barrier 0 in block `b` of a function whose cycle `{h, b}` has two
entries meets every other premise, and `Grid.fire` refuses it (`fire_two`). The same thread in a
function whose cycle `{h, b}` has one entry is released (`fire_one`). The `mma`'s: a warp of 32
lanes in block `b` at `mma.m16n8k16` with f16 inputs and zero tiles meets every other premise and
faults (`fire_warp_two`); the warp in the cycle with one entry is released, by `Grid.fire_mma`
(`fire_warp_one`). -/

namespace MojoProofTest.OldRelease

open MojoProof.LLVM MojoProof.Sem MojoProof.Sym
open MojoProof.Core FloatLib.Floats.Formats.BinaryInterchange
open MojoProofTest.TensorCoreGrid (mmaF16)

/-- `pass2`'s graph (AlignedRelease.lean): `entry: if c then h else b`, `h: br b`,
`b: if c then exit else h`, `exit: ret`; the cycle `{h, b}` is entered at `h` and at `b`. -/
def two : Func :=
  { linkage := [], cconv := some "ptx_kernel", retAttrs := [], ret := .void, name := "k",
    params := [], group := none, names := #["entry", "h", "b", "exit"],
    blocks := #[⟨0, #[], .condBr .undef 1 2⟩, ⟨1, #[], .br 2⟩, ⟨2, #[], .condBr .undef 3 1⟩,
      ⟨3, #[], .ret none⟩] }

/-- The twin's graph: `entry: br h`, `h: br b`, `b: if c then exit else h`, `exit: ret`; the
cycle `{h, b}` is entered at `h` only. -/
def one : Func :=
  { two with blocks := #[⟨0, #[], .br 1⟩, ⟨1, #[], .br 2⟩, ⟨2, #[], .condBr .undef 3 1⟩,
      ⟨3, #[], .ret none⟩] }

/-- A thread at the start of block `b` of `fn`, no step taken. -/
def thr (fn : Func) : Thread :=
  ⟨[{ fn := fn, label := 2, pc := 0, regs := fun _ => none, prods := fun _ => none,
      allocas := [], dest := none }], 0⟩

/-- The grid of one thread at `thr fn` waiting at barrier 0. -/
def grid (fn : Func) : Grid := { threads := #[.wait (thr fn) .barrier [.bits 32 0] fn], mem := {} }

/-! Block `b` is in a cycle with several entries in `two` and in none in `one`. -/

example : two.irreducible 2 = true := by with_unfolding_all rfl
example : (thr two).irreducibleAt = some ("k", "b") := by with_unfolding_all rfl
example : one.irreducible 2 = false := by with_unfolding_all rfl
example : (thr one).irreducibleAt = none := by with_unfolding_all rfl

/-- `Grid.fire_barrier`'s statement without the conjunct `(u k).irreducibleAt = none`, at context
`c`. -/
def Old (c : Nat → Ctx) : Prop :=
  ∀ (L : Launch) (g : Grid) (b bar : Nat) (u : Nat → Thread) (x : Nat → Val) (d : Nat → Func),
    0 < volume L.block → bar < 16 →
    (∀ k < volume L.block, g.threads[b * volume L.block + k]? =
        some (.wait (u (b * volume L.block + k)) .barrier [x (b * volume L.block + k)]
          (d (b * volume L.block + k))) ∧
      (x (b * volume L.block + k)).word? = some bar ∧
      (u (b * volume L.block + k)).at = (u (b * volume L.block)).at ∧
      (u (b * volume L.block + k)).decisions = (u (b * volume L.block)).decisions) →
    g.fire L c (b * volume L.block) = .ok (some
      ⟨((List.range (volume L.block)).map (b * volume L.block + ·)).foldl
        (fun ts k => ts.set! k (.run ((u k).resume none))) g.threads,
        g.mem.log (.barrier b)⟩)

/-- At every context the fire at `grid two` faults. -/
theorem fire_two (c : Nat → Ctx) : ∃ e, (grid two).fire (launch2 1 1 1 1) c 0 = .error e :=
  ⟨_, by with_unfolding_all rfl⟩

/-- The twin: at every context the fire at `grid one` releases the thread. -/
theorem fire_one (c : Nat → Ctx) : ∃ g', (grid one).fire (launch2 1 1 1 1) c 0 = .ok (some g') :=
  ⟨_, by with_unfolding_all rfl⟩

/-- **The barrier's statement without the premise is false at every context.** -/
theorem old_false (c : Nat → Ctx) : ¬ Old c := by
  intro h
  have hv : volume (launch2 1 1 1 1).block = 1 := rfl
  have := h (launch2 1 1 1 1) (grid two) 0 0 (fun _ => thr two) (fun _ => .bits 32 0)
    (fun _ => two) (by rw [hv]; decide) (by decide) (by
      intro k hk
      rw [hv] at hk
      obtain rfl : k = 0 := by omega
      exact ⟨by with_unfolding_all rfl, by with_unfolding_all rfl, rfl, rfl⟩)
  obtain ⟨e, he⟩ := fire_two c
  rw [Nat.zero_mul, he] at this
  cases this

/-! ### `mma` -/

/-- `Grid.fire_mma`'s statement without the conjunct `(u j).irreducibleAt = none`, at context
`c`. -/
def OldMma (c : Nat → Ctx) : Prop :=
  ∀ (L : Launch) (g : Grid) (n : Nat) (v : Mma) (FA FB FC : Frag) (fi : FloatFormat),
    mmaFrags v = some (FA, FB, FC) → gridFmt v.ab = some fi → v.cd = .float →
    n % volume L.block - n % volume L.block % 32 + 32 ≤ volume L.block →
    ∀ (TA TB TC : Nat → Nat → Nat),
    (∀ i j, TA i j < 2 ^ (abForm v.ab).width ∧ wordFinite fi (TA i j) = true) →
    (∀ i j, TB i j < 2 ^ (abForm v.ab).width ∧ wordFinite fi (TB i j) = true) →
    (∀ i j, TC i j < 2 ^ 32 ∧ wordFinite .binary32 (TC i j) = true) →
    ∀ (u : Nat → Thread) (d : Nat → Func),
    (∀ j < 32, g.threads[n - n % volume L.block % 32 + j]? =
      some (.wait (u j) (.mma v) (encode (abForm v.ab) FA TA j ++ encode (abForm v.ab) FB TB j ++
        encode (accForm v.cd) FC TC j) (d j)) ∧ (u j).at = (u (n % volume L.block % 32)).at ∧
        (u j).decisions = (u (n % volume L.block % 32)).decisions) →
    (∀ j < 32, ∀ a ∈ (d j).retAttrs, (∀ t lo hi, a ≠ .range t lo hi) ∧
      a ≠ .flag "nonnull" ∧ ∀ k, a ≠ .int "align" k) →
    ∃ y g', g.fire L c n = .ok (some g') ∧ g'.mem = g.mem ∧
      (∀ k, k < n - n % volume L.block % 32 ∨ n - n % volume L.block % 32 + 32 ≤ k →
        g'.threads[k]? = g.threads[k]?) ∧
      (∀ j < 32, g'.threads[n - n % volume L.block % 32 + j]? =
        some (.run ((u j).resume (some (y j))))) ∧
      ∀ i < v.m, ∀ j < 8, FC.gather (resElem (accForm v.cd) y) i j =
        L.acc.bits fi (fun k : Fin v.k => TA i k) (fun k : Fin v.k => TB k j) (TC i j)

/-- Lane `j`'s operands at the zero tiles. -/
def zargs (j : Nat) : List Val :=
  encode (abForm mmaF16.ab) (fragA 2 2 2) (fun _ _ => 0) j ++
    encode (abForm mmaF16.ab) (fragB 2 2) (fun _ _ => 0) j ++
    encode (accForm mmaF16.cd) (fragC 2 1) (fun _ _ => 0) j

/-- A warp of 32 lanes at `thr fn`, each waiting at `mma.m16n8k16` with the zero tiles. -/
def warp (fn : Func) : Grid :=
  { threads := Array.ofFn (n := 32) fun j => .wait (thr fn) (.mma mmaF16) (zargs j) fn,
    mem := {} }

/-- The block of `launch2 1 1 32 1` has 32 threads. -/
theorem vol32 : volume (launch2 1 1 32 1).block = 32 := rfl

/-- Each lane of `warp fn` waits at the `mma` with its operands, at one site and decisions. -/
theorem lanes (fn : Func) :
    ∀ j < 32, (warp fn).threads[0 - 0 % volume (launch2 1 1 32 1).block % 32 + j]? =
    some (.wait (thr fn) (.mma mmaF16) (zargs j) fn) ∧ (thr fn).at = (thr fn).at ∧
    (thr fn).decisions = (thr fn).decisions := by
  intro j hj
  refine ⟨?_, rfl, rfl⟩
  rw [vol32, Nat.zero_mod, Nat.sub_zero, Nat.zero_add]
  simp only [warp, Array.getElem?_ofFn, hj, dite_true]

/-- The zero tile's entries are finite f16 words. -/
theorem zero16 :
    ∀ i j : Nat, (fun _ _ => 0 : Nat → Nat → Nat) i j < 2 ^ (abForm mmaF16.ab).width ∧
    wordFinite .binary16 ((fun _ _ => 0 : Nat → Nat → Nat) i j) = true :=
  fun _ _ => ⟨Nat.two_pow_pos _, by with_unfolding_all rfl⟩

/-- The zero tile's entries are finite f32 words. -/
theorem zero32 : ∀ i j : Nat, (fun _ _ => 0 : Nat → Nat → Nat) i j < 2 ^ 32 ∧
    wordFinite .binary32 ((fun _ _ => 0 : Nat → Nat → Nat) i j) = true :=
  fun _ _ => ⟨Nat.two_pow_pos _, by with_unfolding_all rfl⟩

/-- At every context the fire at `warp two` faults. -/
theorem fire_warp_two (c : Nat → Ctx) : ∃ e, (warp two).fire (launch2 1 1 32 1) c 0 = .error e :=
  ⟨_, by with_unfolding_all rfl⟩

/-- The twin, by `Grid.fire_mma`: at every context the fire at `warp one` is released. -/
theorem fire_warp_one (c : Nat → Ctx) :
    ∃ g', (warp one).fire (launch2 1 1 32 1) c 0 = .ok (some g') := by
  obtain ⟨_, g', hf, -⟩ := Grid.fire_mma (L := launch2 1 1 32 1) (c := c) (g := warp one)
    (n := 0) (v := mmaF16) (FA := fragA 2 2 2) (FB := fragB 2 2) (FC := fragC 2 1) (fi := .binary16)
    rfl rfl rfl (by rw [vol32]) (fun _ _ => 0) (fun _ _ => 0) (fun _ _ => 0) zero16 zero16 zero32
    (u := fun _ => thr one) (d := fun _ => one)
    (fun j hj => ⟨(lanes one j hj).1, rfl, rfl, by with_unfolding_all rfl⟩)
    (fun _ _ a ha => by simp [one, two] at ha)
  exact ⟨g', hf⟩

/-- **The `mma`'s statement without the premise is false at every context.** -/
theorem old_mma_false (c : Nat → Ctx) : ¬ OldMma c := by
  intro h
  obtain ⟨e, he⟩ := fire_warp_two c
  obtain ⟨_, g', hf, -⟩ := h (launch2 1 1 32 1) (warp two) 0 mmaF16 (fragA 2 2 2) (fragB 2 2)
    (fragC 2 1) .binary16 rfl rfl rfl (by rw [vol32]) (fun _ _ => 0) (fun _ _ => 0) (fun _ _ => 0)
    zero16 zero16 zero32
    (fun _ => thr two) (fun _ => two) (lanes two) (fun _ _ a ha => by simp [two] at ha)
  rw [he] at hf
  cases hf

end MojoProofTest.OldRelease
