import MojoProof.Kernels.FootSound
import MojoProof.Kernels.SpecTorch

/-!
# Fills sound at every launch of their footprint

`Kernel.sound_of_foot_ok` (MojoProof/Kernels/FootSound.lean) gives `Kernel.Sound` at every launch
of a footprint's launch test from a value step `Kernel.Foot.StepV`. This module discharges that
step once for the family of fills, for every program the two tests below accept, and carries
the result to the fill spec `Spec.fill` and to TorchLean's `Tensor.full`.

* `MojoProof.Sym.Kernel.Foot.oneOut`: the test that the footprint writes one buffer, parameter
  `q`, with no partner (`xor = none`) and element width `w`.
* `MojoProof.Sym.Kernel.lastConst`: the test of a path that it is one block whose effects are
  `load`s and then one `store` of an integer constant, to a store statement of a type that the
  constant encodes to the bytes `v` at.
* `MojoProof.Sym.Kernel.Foot.elem_of_accs`: a thread's step of `Elem` from the blocks after its
  run and the footprint's accesses (`Kernel.Foot.Accs`), at a footprint of `oneOut`: every
  access the footprint allows is owned (`Elem.Own`) at the cells `Kernel.cellOf · * w`.
* `MojoProof.Sym.Kernel.Foot.stepV_const`: `Kernel.Foot.StepV` at every start, for every
  footprint of `oneOut` and paths each of `lastConst`, at the bytes `v` for every thread: the
  store's pointer is the footprint's access (`Kernel.Foot.Accs` on the run's trace), its bytes
  the constant's.
* `MojoProof.Sym.Kernel.sound_const_of_foot`: `Kernel.Sound` for `Elem.Out` at every launch of
  the launch test, arguments and memory of `F.Pre`, from the footprint's equation, its entry
  check, `Kernel.progOk` and the two tests.
* `MojoProof.Sym.Elem.Out.fill`: `Elem.Out` at the cells `t * w`, every thread's bytes `v`,
  gives `Spec.fill`.
* `MojoProof.Sym.Kernel.sound_fill_of_foot`, `MojoProof.Sym.Kernel.sound_full_of_foot`: at a
  kernel without a literal stride (`Kernel.fnStride fn = none`, so `Kernel.cellOf` is the
  thread's number), `Spec.fill` of the launch's thread count and TorchLean's `Tensor.full` of an
  element `v` decodes to.
* `mojo_fill n := s P fn q w v`: the command that states and proves `n`, the fill spec at every
  launch of a `mojo_foot` theorem `s`'s footprint, for one kernel, with the tests decided.
* `mojo_full n := s P fn q w v t enc a`: the same against TorchLean's `Tensor.full s a` at every
  shape, the decoding of `v` at `t` to `enc a` decided too.

Each covers every program whose footprint and paths pass the tests, at every launch of its launch
test; MojoProofTest/FootSoundFill.lean has set_buf as the instance. A path of more than one block
(a store under a guard, as cumsum's row_chain_clear) or a stored value that is not a constant is
not covered. Nothing here is trusted.
-/

namespace MojoProof.Sym

open MojoProof.LLVM MojoProof.Sem TorchLean

/-- **A footprint that writes one buffer**: for footprint `F`, parameter `q` and width `w`, some
buffer of `F` is written, and each written one is parameter `q`'s, with no partner
(`xor = none`) and element width `w` (`Kernel.FootBuf.width`). -/
def Kernel.Foot.oneOut (F : Kernel.Foot) (q w : Nat) : Bool :=
  F.bufs.any (·.writes) &&
    F.bufs.all fun e => !e.writes || (e.param == q && e.xor.isNone && e.width == w)

/-- **A path that is one block of loads and a constant's store**: for layout `l`, kernel `fn`
and bytes `v`, the path is one block, its effects are `load`s and then one `store` of the
integer constant `.int W i`, at a statement of `fn` that stores a value of type `t`, and the
constant encodes at `t` to `v` (`Layout.encode`). -/
def Kernel.lastConst (l : Layout) (fn : Func) (v : List MemByte) :
    List (Nat × List Cond × Summary) → Bool
  | [(_, _, S)] => match S.effs.getLast? with
    | some (.store lbl pc (.int W i) _) =>
      (S.effs.dropLast.all fun e => e matches .load ..) &&
        match fn.stmtAt lbl pc with
        | some ⟨_, .store _ ⟨t, _⟩ ⟨.ptr _, _⟩ _, _⟩ =>
          l.encode t (.bits W (BitVec.ofInt W i)) == some v
        | _ => false
    | _ => false
  | _ => false

/-- **What `Kernel.lastConst` accepts**, for every layout `l`, kernel `fn`, bytes `v` and path
`(l₀, ds, S) :: q` it accepts: the path is one block (`q = []`) whose effects are loads `es`
and then a `store` of a constant `.int W i` at a statement of `fn` storing type `t`, at which
the constant encodes to `v`. -/
theorem Kernel.lastConst_spec {l : Layout} {fn : Func} {v : List MemByte} {l₀ : Nat}
    {ds : List Cond} {S : Summary} {q : List (Nat × List Cond × Summary)}
    (h : Kernel.lastConst l fn v ((l₀, ds, S) :: q) = true) :
    q = [] ∧ ∃ es lbl pc W i p r vol t tv a pv al md,
      S.effs = es ++ [.store lbl pc (.int W i) p] ∧ (es.all fun e => e matches .load ..) = true ∧
      fn.stmtAt lbl pc = some ⟨r, .store vol ⟨t, tv⟩ ⟨.ptr a, pv⟩ al, md⟩ ∧
      l.encode t (.bits W (BitVec.ofInt W i)) = some v := by
  cases q with
  | cons _ _ => simp [Kernel.lastConst] at h
  | nil =>
    refine ⟨rfl, ?_⟩
    unfold Kernel.lastConst at h
    split at h
    · rename_i lbl pc W i p hl
      simp only [Bool.and_eq_true] at h
      obtain ⟨hld, h⟩ := h
      split at h
      · rename_i r vol t tv a pv al md hs
        exact ⟨_, lbl, pc, W, i, p, r, vol, t, tv, a, pv, al, md,
          (List.dropLast_append_getLast? _ hl).symm, hld, hs, beq_iff_eq.1 h⟩
      · cases h
    · cases h

/-- **A thread's step of `Elem` from its blocks and the footprint's accesses**, for every
footprint `F` that writes one buffer (`Kernel.Foot.oneOut F q w`), kernel `fn`, arguments `args`
whose parameter `q` names block `o`, launch `L`, memories `m₀`, `M` and `me`, thread `k` and
bytes `bs`: if `M` meets `Elem` from `m₀` after `k` threads at the cells `Kernel.cellOf fn L t *
w` of `w` bytes, `me`'s trace has the footprint's accesses at `k + 1` (at the indices and widths
of `Kernel.sound_of_foot_ok`), `me`'s block `o` is `M`'s with `bs k` put at thread `k`'s cell
and `me`'s other blocks are `M`'s, then `me` meets `Elem` after `k + 1` threads
(`Elem.succ`): each access the footprint allows is a read of a block other than `o`, or the `w`
bytes of its thread's cell of block `o`. -/
theorem Kernel.Foot.elem_of_accs {F : Kernel.Foot} {fn : Func} {args : List Val} {L : Launch}
    {q o w k : Nat} {m₀ M me : Mem} {bs : Nat → Option (List MemByte)}
    (hF : Kernel.Foot.oneOut F q w = true) (hq : Kernel.argBlock fn args q = some o)
    (hE : Elem m₀ o w (fun t => Kernel.cellOf fn L t * w) bs k M)
    (hA : Kernel.Foot.Accs F fn args
      (Kernel.pairIx (fun _ => Kernel.cellOf fn L) fun e => e.xor.map (Kernel.wordArg args))
      Kernel.FootBuf.width (k + 1) me.trace)
    (hout : me.blocks o = (M.blocks o).map fun blk =>
      (bs k).elim blk (blk.put (Kernel.cellOf fn L k * w)))
    (hrest : ∀ b, b ≠ o → me.blocks b = M.blocks b) :
    Elem m₀ o w (fun t => Kernel.cellOf fn L t * w) bs (k + 1) me := by
  unfold Kernel.Foot.oneOut at hF
  simp only [Bool.and_eq_true, List.any_eq_true, List.all_eq_true, Bool.or_eq_true,
    Bool.not_eq_true', beq_iff_eq, Option.isNone_iff_eq_none] at hF
  obtain ⟨⟨e₀, he₀, hw₀⟩, hF⟩ := hF
  have hb : ∀ e ∈ F.bufs, e.writes = true →
      Kernel.argBlock fn args e.param = some o ∧ e.xor = none ∧ e.width = w := by
    intro e he hwe
    rcases hF e he with h | ⟨⟨hp, hx⟩, hw⟩
    · rw [h] at hwe; cases hwe
    · exact ⟨hp ▸ hq, hx, hw⟩
  refine hE.succ hout hrest fun a ha => .inr ?_
  rcases (hA a ha).2 with ⟨hn, hwr, hat⟩ | ⟨e, he, hwe, hab, hinv, ⟨j, hj, hoff⟩, hlen⟩
  · have hne : a.ptr.block ≠ o := fun h' => hn e₀ he₀ hw₀ (by rw [h']; exact (hb e₀ he₀ hw₀).1)
    exact ⟨fun h' => absurd h' hne, fun _ => ⟨hwr, hat⟩, fun _ => hne⟩
  · obtain ⟨hpo, hx, hw⟩ := hb e he hwe
    have hbo : a.ptr.block = o := (Option.some.inj (hab.symm.trans hpo))
    rw [Kernel.pairIx_none (by rw [hx]; rfl)] at hj
    subst hj
    rw [hw] at hoff hlen
    refine ⟨fun _ => ?_, fun h' => absurd hbo h', fun hi => by rw [hinv] at hi; cases hi⟩
    dsimp only
    rw [hoff, hlen]
    omega

/-- **The value step of a constant's store**, for every footprint `F` that writes one buffer
(`Kernel.Foot.oneOut F q w`), program, kernel `fn`, launch `L`, arguments `args` whose parameter
`q` names block `o`, memory, choices and start, and paths each one block of loads and a
constant's store whose bytes are `v` (`Kernel.lastConst` at the program's layout): the footprint's
value step `Kernel.Foot.StepV` at the indices and widths of `Kernel.sound_of_foot_ok`, with
thread `t`'s cell `Kernel.cellOf fn L t * w` and the bytes `v` at every thread. The loads keep
the blocks (`SEff.foldlM_loads_blocks`); the store (`Mem.store_inv`) is the run's last access,
which `Kernel.Foot.Accs` puts at the thread's cell of block `o`; `Kernel.Foot.elem_of_accs`. -/
theorem Kernel.Foot.stepV_const {F : Kernel.Foot} {prog : Program} {fn : Func} {L : Launch}
    {args : List Val} {m : Mem} {ch : Nat → Nat} {ω : Nat → Nat → Nat} {g : Grid}
    {c : Nat → Ctx} (h : Grid.start prog fn L args m ch ω = .ok (g, c))
    {paths : List (List (Nat × List Cond × Summary))} {q o w : Nat} {v : List MemByte}
    (hF : Kernel.Foot.oneOut F q w = true) (hq : Kernel.argBlock fn args q = some o)
    (hs : paths.all (Kernel.lastConst prog.layout fn v) = true)
    (hfn : prog.entry fn.name = some fn := by mojo_entry) :
    Kernel.Foot.StepV F fn args
      (Kernel.pairIx (fun _ => Kernel.cellOf fn L) fun e => e.xor.map (Kernel.wordArg args))
      Kernel.FootBuf.width false paths g c o w (fun t => Kernel.cellOf fn L t * w)
      (fun _ => some v) := by
  intro k hk M f _ _ hE hf l₀ ds S p hp _ _ me hrun hA
  obtain ⟨rfl, es, lbl, pc, W, i, ptr, r, vol, t, tv, a, pv, al, md, heq, hld, hst, henc⟩ :=
    Kernel.lastConst_spec (List.all_eq_true.1 hs _ hp)
  obtain ⟨-, hprog, hfn', -, hwho, -⟩ := Kernel.start_entry h hk hf M 0 hfn
  generalize hV : Valuation.entry (c k) 0 M f = V at hrun hprog hfn' hwho
  have hVm : V.mem = M := by rw [← hV]; rfl
  have hst' : V.stmt lbl pc = some ⟨r, .store vol ⟨t, tv⟩ ⟨.ptr a, pv⟩ al, md⟩ := by
    show V.fn.stmtAt lbl pc = _
    rw [hfn']; exact hst
  simp only [Valuation.lastWith, SEff.run, heq, List.foldlM_append] at hrun
  obtain ⟨m₁, h₁, h₂⟩ := Except.bind_eq_ok.1 hrun
  have hb₁ : m₁.blocks = M.blocks := (SEff.foldlM_loads_blocks hld h₁).trans (by rw [hVm])
  simp only [List.foldlM_cons, List.foldlM_nil] at h₂
  obtain ⟨m₂, h₂, h₃⟩ := Except.bind_eq_ok.1 h₂
  cases h₃
  simp only [SEff.apply, hst', SVal.eval, pure, Except.pure, bind, Except.bind] at h₂
  obtain ⟨y, -, h₂⟩ := Except.bind_eq_ok.1 h₂
  obtain ⟨ad, -, h₂⟩ := Except.bind_eq_ok.1 h₂
  obtain ⟨blk, bs', hc, -, hbs, rfl⟩ := Mem.store_inv h₂
  rw [hprog, henc] at hbs
  cases hbs
  have hblk : m₁.blocks ad.block = some blk := (Mem.check_inv hc).1
  obtain ⟨-, hacc⟩ := hA _ (List.mem_cons_self ..)
  have hF₀ := hF
  unfold Kernel.Foot.oneOut at hF
  simp only [Bool.and_eq_true, List.all_eq_true, Bool.or_eq_true, Bool.not_eq_true', beq_iff_eq,
    Option.isNone_iff_eq_none] at hF
  rcases hacc with ⟨-, hwr, -⟩ | ⟨e, he, hwe, hab, -, ⟨j, hj, hoff⟩, -⟩
  · cases hwr
  obtain ⟨⟨hpq, hx⟩, hw⟩ := (hF.2 e he).resolve_left (by rw [hwe]; decide)
  have hbo : ad.block = o := Option.some.inj (hab.symm.trans (hpq ▸ hq))
  rw [Kernel.pairIx_none (by rw [hx]; rfl)] at hj
  dsimp only at hj hoff
  rw [hwho] at hj
  subst hj
  rw [hw] at hoff
  refine Kernel.Foot.elem_of_accs hF₀ hq hE hA ?_ ?_
  · have ho : ad.off.toNat = Kernel.cellOf fn L k * w := by omega
    rw [← hb₁, ← hbo, hblk]
    simp [Mem.log, Mem.set, ho]
  · intro b hb
    rw [← hb₁]
    simp [Mem.log, Mem.set, hbo, hb]

/-- **A fill sound at every launch of its footprint**, for every footprint `F` that writes one
buffer (`Kernel.Foot.oneOut F q w`), program, kernel `fn`, launch `L` of the launch test,
arguments whose parameter `q` names block `o`, memory of `F.Pre`, admission and paths each one
block of loads and a constant's store of bytes `v` (`Kernel.lastConst`): from the footprint's
equation `hF`, the entry check `hc` and `Kernel.progOk` (`hp`), as `mojo_foot` gives them, the
kernel is `Kernel.Sound` for `Elem.Out`: block `o` is the caller's with `v` put at each thread's
cell `Kernel.cellOf fn L t * w` in turn, every other block of the caller's unchanged
(`Kernel.sound_of_foot_ok` at `Kernel.Foot.stepV_const`). -/
theorem Kernel.sound_const_of_foot {F : Kernel.Foot} {prog : Program} {fn : Func} {L : Launch}
    {args : List Val} {m : Mem} {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop}
    {paths : List (List (Nat × List Cond × Summary))} {q o w : Nat} {v : List MemByte}
    (hF : Kernel.footOf prog fn paths = some F)
    (hc : coversEntryWith false prog fn paths = true) (hp : Kernel.progOk prog fn paths F = true)
    (hL : F.launch L = true) (hP : F.Pre fn prog.layout args m)
    (hO : Kernel.Foot.oneOut F q w = true) (hq : Kernel.argBlock fn args q = some o)
    (hs : paths.all (Kernel.lastConst prog.layout fn v) = true)
    (hfn : prog.entry fn.name = some fn := by mojo_entry)
    (hsh : sharedFits prog.layout prog.module.globals.toList L.dynShared = true := by rfl) :
    Kernel.Sound prog fn L args m adm (fun m => some m.blocks)
      (Elem.Out m o (fun t => Kernel.cellOf fn L t * w) (fun _ => some v)
        (volume L.grid * volume L.block)) :=
  Kernel.sound_of_foot_ok hF hc hp hL hP
    (fun _ _ _ _ _ h => Kernel.Foot.stepV_const h hO hq hs hfn) hfn hsh

/-- **`Elem.Out` of one value at every cell is the fill spec**, for every memory `m` with a block
`o`, width `w`, count `N`, bytes `v` of length `w` and blocks `B`: if `B` is `m`'s blocks with
`v` put at the cells `t * w` of the threads `t < N` (`Elem.Out`), every cell `j < N` of `B`'s
block `o` holds `v` (`Spec.fill`; `Elem.put_read`, the cells `w` apart by `apart_stride`). -/
theorem Elem.Out.fill {m : Mem} {o w N : Nat} {v : List MemByte} {B : Nat → Option Sem.Block}
    (h : Elem.Out m o (fun t => t * w) (fun _ => some v) N B) (hv : v.length = w)
    {x : Sem.Block} (hx : m.blocks o = some x) : Spec.fill o w N v B = true := by
  have hap : Apart (fun i : {i : Nat // (fun _ => some v) i ≠ none} => i.1 * w) w :=
    fun i j hij => by
      have := apart_stride 0 (Nat.le_refl w) i.1 j.1 fun e => hij (Subtype.ext e)
      simpa using this
  simp only [Spec.fill, List.all_eq_true, List.mem_range, beq_iff_eq, Spec.cell, h.1 x hx,
    Option.map_some, Option.some.injEq]
  intro j hj
  rw [Nat.mul_comm, Elem.put_read hap (fun _ _ e => by cases e; exact hv) x (k := j)
    (by simp) N]
  simp [hj]

/-- **A fill without a literal stride sound for the fill spec at every launch of its
footprint**: `Kernel.sound_const_of_foot`'s premises, at a kernel without a literal stride
(`Kernel.fnStride fn = none`, so thread `t`'s cell is `t * w`, `Kernel.cellOf_none`) and bytes
`v` of length `w`, give `Kernel.Sound` for `Spec.fill o w N v` at the launch's thread count `N`:
every cell `j < N` of block `o` holds `v` (`Elem.Out.fill`, block `o` the caller's by `F.Pre`). -/
theorem Kernel.sound_fill_of_foot {F : Kernel.Foot} {prog : Program} {fn : Func} {L : Launch}
    {args : List Val} {m : Mem} {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop}
    {paths : List (List (Nat × List Cond × Summary))} {q o w : Nat} {v : List MemByte}
    (hF : Kernel.footOf prog fn paths = some F)
    (hc : coversEntryWith false prog fn paths = true) (hp : Kernel.progOk prog fn paths F = true)
    (hL : F.launch L = true) (hP : F.Pre fn prog.layout args m)
    (hO : Kernel.Foot.oneOut F q w = true) (hq : Kernel.argBlock fn args q = some o)
    (hs : paths.all (Kernel.lastConst prog.layout fn v) = true)
    (hst : Kernel.fnStride fn = none) (hv : v.length = w)
    (hfn : prog.entry fn.name = some fn := by mojo_entry)
    (hsh : sharedFits prog.layout prog.module.globals.toList L.dynShared = true := by rfl) :
    Kernel.Sound prog fn L args m adm (fun m => some m.blocks)
      (fun B => Spec.fill o w (volume L.grid * volume L.block) v B = true) := by
  have hO' := hO
  unfold Kernel.Foot.oneOut at hO'
  simp only [Bool.and_eq_true, List.any_eq_true, List.all_eq_true, Bool.or_eq_true,
    Bool.not_eq_true', beq_iff_eq, Option.isNone_iff_eq_none] at hO'
  obtain ⟨⟨e, he, hwe⟩, hO'⟩ := hO'
  obtain ⟨cb, hcb, ⟨x, hx, -⟩, -⟩ := hP.bufs e he
  have hpq : e.param = q := by
    rcases hO' e he with h | ⟨⟨h, -⟩, -⟩
    · rw [h] at hwe; cases hwe
    · exact h
  rw [hpq, hq, Option.some.injEq] at hcb
  subst hcb
  refine (Kernel.sound_const_of_foot hF hc hp hL hP hO hq hs hfn hsh).imp fun B hB => ?_
  rw [Kernel.cellOf_none L hst] at hB
  exact Elem.Out.fill hB hv hx

/-- **A fill without a literal stride sound for TorchLean's `full` at every launch of its
footprint**: `Kernel.sound_fill_of_foot`'s premises, a layout's type `t`, map `enc`, element `a`
that `v` decodes to at `t` and shape `s`, give `Kernel.Sound` for "block `o` holds the first `N`
entries of `Tensor.full s a`", `N` the launch's thread count (`Kernel.Sound.full`). -/
theorem Kernel.sound_full_of_foot {α : Type} {F : Kernel.Foot} {prog : Program} {fn : Func}
    {L : Launch} {args : List Val} {m : Mem} {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop}
    {paths : List (List (Nat × List Cond × Summary))} {q o w : Nat} {v : List MemByte}
    (hF : Kernel.footOf prog fn paths = some F)
    (hc : coversEntryWith false prog fn paths = true) (hp : Kernel.progOk prog fn paths F = true)
    (hL : F.launch L = true) (hP : F.Pre fn prog.layout args m)
    (hO : Kernel.Foot.oneOut F q w = true) (hq : Kernel.argBlock fn args q = some o)
    (hs : paths.all (Kernel.lastConst prog.layout fn v) = true)
    (hst : Kernel.fnStride fn = none) (hv : v.length = w) (t : Ty) (enc : α → Val) (a : α)
    (s : Shape) (hd : prog.layout.decode t v = some (enc a))
    (hfn : prog.entry fn.name = some fn := by mojo_entry)
    (hsh : sharedFits prog.layout prog.module.globals.toList L.dynShared = true := by rfl) :
    Kernel.Sound prog fn L args m adm (fun m => some m.blocks)
      (Spec.Holds prog.layout t enc o w (volume L.grid * volume L.block) (Tensor.full s a)) :=
  (Kernel.sound_fill_of_foot hF hc hp hL hP hO hq hs hst hv hfn hsh).full _ t enc a s hd

/-- `mojo_fill n := s P fn q w v`, after a doc comment: the theorem `n`, that kernel `fn` of
program `P` is `Kernel.Sound` for the fill spec `Spec.fill o w N v` (every cell `j < N` of block
`o` holds `v`, `N` the launch's thread count) at every launch of the launch test of `s.foot`,
every arguments whose parameter `q` names block `o` and every memory of `s.foot.Pre`, where `s`
is a `mojo_foot` theorem of `fn` (its `s.foot`, `s.foot_eq` and `s.covers`):
`Kernel.sound_fill_of_foot`, its tests `Kernel.progOk`, `Kernel.Foot.oneOut`,
`Kernel.lastConst`, `Kernel.fnStride` and the length of `v` decided by `decide +kernel`. A kernel
whose footprint or paths fail a test is refused with `decide`'s error. -/
syntax (name := mojoFill) docComment "mojo_fill " ident " := " ident term:max term:max term:max
  term:max term:max : command

macro_rules
  | `($doc:docComment mojo_fill $n := $s $P $fn $q $w $v) => do
    let foot := Lean.mkIdent (s.getId ++ `foot)
    let footEq := Lean.mkIdent (s.getId ++ `foot_eq)
    let covers := Lean.mkIdent (s.getId ++ `covers)
    `($doc:docComment
      theorem $n {L : Launch} {args : List Val} {m : Mem}
          {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop} (hL : Kernel.Foot.launch $foot L = true)
          (hP : Kernel.Foot.Pre $foot $fn ($P).layout args m) {o : Nat}
          (hq : Kernel.argBlock $fn args $q = some o) :
          Kernel.Sound $P $fn L args m adm (fun m => some m.blocks)
            (fun B => Spec.fill o $w (volume L.grid * volume L.block) $v B = true) :=
        Kernel.sound_fill_of_foot $footEq $covers (by decide +kernel) hL hP (by decide +kernel) hq
          (by decide +kernel) (by decide +kernel) (by decide +kernel))

/-- `mojo_full n := s P fn q w v t enc a`, after a doc comment: the theorem `n`, that kernel `fn`
of program `P` is `Kernel.Sound` for "block `o` holds the first `N` entries of TorchLean's
`Tensor.full sh a`", its `w`-byte cells read at type `t` through `enc` (`Spec.Holds`), `N` the
launch's thread count, at every shape `sh`, every launch of the launch test of `s.foot`, every
arguments whose parameter `q` names block `o` and every memory of `s.foot.Pre`, where `s` is a
`mojo_foot` theorem of `fn`: `Kernel.sound_full_of_foot`, its tests as `mojo_fill`'s and the
decoding of `v` at `t` to `enc a` (`Layout.decode`) decided by `decide +kernel`. A kernel whose
footprint, paths or bytes fail a test is refused with `decide`'s error. -/
syntax (name := mojoFull) docComment "mojo_full " ident " := " ident term:max term:max term:max
  term:max term:max term:max term:max term:max : command

macro_rules
  | `($doc:docComment mojo_full $n := $s $P $fn $q $w $v $t $enc $a) => do
    let foot := Lean.mkIdent (s.getId ++ `foot)
    let footEq := Lean.mkIdent (s.getId ++ `foot_eq)
    let covers := Lean.mkIdent (s.getId ++ `covers)
    let vN := Lean.mkIdent `v
    `($doc:docComment
      theorem $n {L : Launch} {args : List Val} {m : Mem}
          {adm : (Nat → Nat) → (Nat → Nat → Nat) → Prop} (hL : Kernel.Foot.launch $foot L = true)
          (hP : Kernel.Foot.Pre $foot $fn ($P).layout args m) {o : Nat}
          (hq : Kernel.argBlock $fn args $q = some o) (sh : Shape) :
          Kernel.Sound $P $fn L args m adm (fun m => some m.blocks)
            (Spec.Holds ($P).layout $t $enc o $w (volume L.grid * volume L.block)
              (Tensor.full sh $a)) :=
        Kernel.sound_full_of_foot ($vN := $v) $footEq $covers (by decide +kernel) hL hP
          (by decide +kernel) hq
          (by decide +kernel) (by decide +kernel) (by decide +kernel) $t $enc $a sh
          (by decide +kernel))

end MojoProof.Sym
